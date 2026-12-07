# -*- coding: utf-8 -*-
"""A stand-in for Assetto Corsa's `ac` / `acsys` modules.

Simulates a field of cars lapping a circuit so the real plugin code can run
outside the game (development, tests, demos). Only the API surface the
plugin uses is implemented, and a few calls deliberately return the same odd
values the game does (e.g. -1 instead of a string for a bad car id).

Kept Python 3.3 compatible so it can also run on AC's own python33.dll.
"""
import math
import sys
import types

CS_NAMES = (
    "SpeedMS,SpeedMPH,SpeedKMH,Gas,Brake,Clutch,Gear,Aero,BestLap,CamberRad,"
    "AccG,CGHeight,DriftBestLap,DriftLastLap,DriftPoints,DriveTrainSpeed,DY,"
    "RPM,Load,InstantDrift,IsDriftInvalid,IsEngineLimiterOn,LapCount,"
    "LapInvalidated,LapTime,LastFF,LastLap,LocalAngularVelocity,LocalVelocity,"
    "Mz,NdSlip,NormalizedSplinePosition,PerformanceMeter,SlipAngle,"
    "SlipAngleContactPatch,SlipRatio,SpeedTotal,Steer,SuspensionTravel,"
    "TurboBoost,TyreDirtyLevel,TyreContactNormal,TyreContactPoint,"
    "TyreHeadingVector,TyreLoadedRadius,TyreRadius,TyreRightVector,TyreSlip,"
    "TyreSurfaceDef,TyreVelocity,Velocity,WheelAngularSpeed,WorldPosition,"
    "Caster,CurrentTyresCoreTemp,LastTyresTemp,DynamicPressure,RideHeight,"
    "ToeInDeg,CamberDeg,KersCharge,KersInput,DrsAvailable,DrsEnabled,"
    "EngineBrake,ERSRecovery,ERSDelivery,ERSHeatCharging,ERSCurrentKJ,"
    "ERSMaxJ,RaceFinished,P2PStatus,P2PActivations"
).split(",")

DRIVERS = [
    "You", "Marta Vidal", "Kenji Arakawa", "Ole Brandt", "Priya Nair",
    "Tomás Herrera", "Lucie Fontaine", "Dario Conti", "Sven Åkesson",
    "Amara Okafor", "Jack Whitlock", "Mei Tanaka", "Rafael Souza",
    "Nikolai Petrov", "Hana Kobayashi", "Elias Lindqvist", "Zoë Marchand",
    "Callum Reid", "Ines Carvalho", "Viktor Halász",
]
MODELS = ["ks_ferrari_488_gt3", "ks_porsche_911_gt3_r_2016", "ks_mclaren_650_gt3",
          "ks_audi_r8_lms_2016", "ks_lamborghini_huracan_gt3"]


class SimCar(object):
    def __init__(self, car_id, lap_time, start_spline, parked=False):
        self.car_id = car_id
        self.base_lap = lap_time
        self.spline = start_spline
        self.laps = 0
        self.lap_time = 0.0
        self.last_lap = 0
        self.best_lap = 0
        self.speed = 0.0
        self.parked = parked
        self.gas = 0.0
        self.brake = 0.0
        # Laps travelled since the start; negative while still behind the
        # line on the grid. This is what decides race order.
        self.progress = start_spline - 1.0 if start_spline > 0.5 else start_spline


class World(object):
    """A deterministic little race: nothing random, so tests are stable."""

    def __init__(self, cars=20, track_length=5793.0):
        self.track_length = track_length
        self.time = 0.0
        self.cars = []
        for i in range(cars):
            lap = 104.0 + ((i * 7) % 11) * 0.45 if i else 106.2
            # Start strung out behind the line, like a rolling start.
            start = (1.0 - 0.004 * i) % 1.0
            self.cars.append(SimCar(i, lap, start, parked=(i == cars - 1 and cars > 3)))
        if self.cars[-1].parked:
            self.cars[-1].spline = 0.02

    def step(self, dt):
        self.time += dt
        for car in self.cars:
            if car.parked:
                car.speed = 0.0
                continue
            # Pace wobbles around the lap so gaps breathe like real ones.
            wobble = 1.0 + 0.35 * math.sin(car.spline * 2.0 * math.pi * 3.0 + car.car_id)
            rate = wobble / car.base_lap
            car.speed = rate * self.track_length
            car.gas = max(0.0, min(1.0, 0.5 + 0.8 * math.cos(car.spline * 6.0 * math.pi)))
            car.brake = max(0.0, -math.cos(car.spline * 6.0 * math.pi) - 0.6) * 2.5
            car.spline += rate * dt
            car.progress += rate * dt
            car.lap_time += dt
            if car.spline >= 1.0:
                car.spline -= 1.0
                # The first crossing of a rolling start does not count as a lap.
                if car.lap_time > car.base_lap * 0.5:
                    car.laps += 1
                    car.last_lap = int(car.lap_time * 1000.0)
                    if car.best_lap == 0 or car.last_lap < car.best_lap:
                        car.best_lap = car.last_lap
                car.lap_time = 0.0

    def realtime_position(self, car_id):
        """0-based, like ac.getCarRealTimeLeaderboardPosition."""
        mine = self.cars[car_id].progress
        return sum(1 for c in self.cars if c.progress > mine)

    def world_position(self, car):
        angle = car.spline * 2.0 * math.pi
        return (900.0 * math.cos(angle), 0.0, 520.0 * math.sin(angle) * (1.0 + 0.3 * math.cos(angle * 2.0)))


def build_modules(world):
    """Returns (ac, acsys) module objects backed by `world`."""
    acsys = types.ModuleType("acsys")

    class CS(object):
        pass

    for index, name in enumerate(CS_NAMES):
        setattr(CS, name, index)
    acsys.CS = CS

    ac = types.ModuleType("ac")
    ac.logged = []
    ac.labels = {}

    def valid(car_id):
        return isinstance(car_id, int) and 0 <= car_id < len(world.cars)

    def getCarState(car_id, key, *extra):
        if not valid(car_id):
            return -1
        car = world.cars[car_id]
        if key == CS.NormalizedSplinePosition:
            return car.spline
        if key == CS.SpeedMS:
            return car.speed
        if key == CS.WorldPosition:
            return world.world_position(car)
        if key == CS.LapCount:
            return car.laps
        if key == CS.LapTime:
            return int(car.lap_time * 1000.0)
        if key == CS.LastLap:
            return car.last_lap
        if key == CS.BestLap:
            return car.best_lap
        if key == CS.Gas:
            return car.gas
        if key == CS.Brake:
            return car.brake
        if key == CS.Clutch:
            return 1.0
        if key == CS.Steer:
            return 90.0 * math.sin(car.spline * 2.0 * math.pi * 6.0)
        if key == CS.Gear:
            return 2 + int(car.speed // 14.0)
        if key == CS.RPM:
            return 4000.0 + (car.speed % 14.0) * 280.0
        if key == CS.PerformanceMeter:
            return 0.25 * math.sin(world.time * 0.2)
        return 0

    ac.getCarState = getCarState
    ac.getCarsCount = lambda: len(world.cars)
    ac.getFocusedCar = lambda: 0
    ac.getDriverName = lambda car_id: DRIVERS[car_id % len(DRIVERS)] if valid(car_id) else -1
    ac.getCarName = lambda car_id: MODELS[car_id % len(MODELS)] if valid(car_id) else -1
    ac.getTrackName = lambda car_id: "monza"
    ac.getTrackConfiguration = lambda car_id: ""
    ac.getTrackLength = lambda car_id: world.track_length
    ac.getServerName = lambda: ""
    ac.isConnected = lambda car_id: 1 if valid(car_id) else 0
    ac.isCarInPitline = lambda car_id: 1 if valid(car_id) and world.cars[car_id].parked else 0
    ac.isCarInPit = lambda car_id: 1 if valid(car_id) and world.cars[car_id].parked else 0
    ac.getCarLeaderboardPosition = lambda car_id: world.realtime_position(car_id) + 1 if valid(car_id) else -1
    ac.getCarRealTimeLeaderboardPosition = lambda car_id: world.realtime_position(car_id) if valid(car_id) else -1

    # App-window API: just enough to let acMain build its status window.
    ac.newApp = lambda name: 1
    ac.setSize = lambda *args: 1
    ac.setPosition = lambda *args: 1
    ac.addLabel = lambda window, text: len(ac.labels) + 100

    def setText(label, text):
        ac.labels[label] = text
        return 1

    ac.setText = setText
    ac.log = lambda message: ac.logged.append(message) or 1
    ac.console = ac.log
    return ac, acsys


def install(world=None):
    """Registers the fakes as `ac` and `acsys`; returns the world."""
    if world is None:
        world = World()
    ac, acsys = build_modules(world)
    sys.modules["ac"] = ac
    sys.modules["acsys"] = acsys
    return world
