import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Sensor;
import Toybox.System;
import Toybox.WatchUi;

class SessionManager {
    var _model as TriathlonModel;
    var _session as ActivityRecording.Session or Null = null;
    var _lastInfo as Activity.Info or Null = null;
    var _currentPower as Number or Null = null;
    var _location as Position.Location or Null = null;
    var _locationQuality as Position.Quality = Position.QUALITY_NOT_AVAILABLE;
    var _lastError as String or Null = null;
    var _lastAutoLapDistance = 0.0;
    var _nextHydrationAt as Number or Null = null;
    var _nextGelAt as Number or Null = null;
    var _alertText as String or Null = null;
    var _alertColor as Number = 0xFFAA00;
    var _alertUntil = 0;
    var _simulationSample = 0;
    var _simDemo = false;
    var _summaryArchiveSaved = false;

    function initialize(model as TriathlonModel) {
        _model = model;
        refreshSimulatorFlag();
        Sensor.setEnabledSensors([
            Sensor.SENSOR_HEARTRATE,
            Sensor.SENSOR_BIKECADENCE,
            Sensor.SENSOR_BIKEPOWER,
            Sensor.SENSOR_BIKESPEED
        ]);
        Sensor.enableSensorEvents(method(:onSensor));
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
    }

    function refreshSimulatorFlag() as Void {
        if (TriathlonIcons.isDebugBuild()) {
            _simDemo = Application.Properties.getValue("simulatorDemo") == 1;
        } else {
            _simDemo = false;
        }
    }

    function start() as Boolean {
        _lastError = null;
        _summaryArchiveSaved = false;
        _lastAutoLapDistance = 0.0;
        _currentPower = null;
        _simulationSample = 0;
        _nextHydrationAt = null;
        _nextGelAt = null;
        _alertText = null;
        _alertUntil = 0;
        refreshSimulatorFlag();
        _model.refreshTargets();
        if (!startStageSession(0)) {
            return false;
        }

        _model.resetHeartRate();
        _lastInfo = Activity.getActivityInfo();
        _model.startStage(0, _lastInfo);
        scheduleFuelingForStage(0, _lastInfo == null || _lastInfo.timerTime == null ? 0 : _lastInfo.timerTime);
        return true;
    }

    function startStageSession(stageIndex as Number) as Boolean {
        var options = fitOptionsForStage(stageIndex);
        _session = ActivityRecording.createSession(options);
        if (!_session.isRecording() && !_session.start()) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrStartSession) as String;
            return false;
        }
        return true;
    }

    function fitOptionsForStage(stageIndex as Number) as Dictionary {
        var stage = _model.stage(stageIndex);
        var kind = _model.stageKind(stageIndex);
        var sport = Activity.SPORT_TRANSITION;
        var subSport = Activity.SUB_SPORT_GENERIC;
        var name = stage[:name] as String;

        if (kind == _model.STAGE_SWIM) {
            sport = Activity.SPORT_SWIMMING;
            subSport = Activity.SUB_SPORT_OPEN_WATER;
        } else if (kind == _model.STAGE_BIKE) {
            sport = Activity.SPORT_CYCLING;
            subSport = Activity.SUB_SPORT_GENERIC;
        } else if (kind == _model.STAGE_RUN) {
            sport = Activity.SPORT_RUNNING;
            subSport = Activity.SUB_SPORT_GENERIC;
        } else if (kind == _model.STAGE_T1) {
            subSport = Activity.SUB_SPORT_RUN_TO_BIKE_TRANSITION;
        } else if (kind == _model.STAGE_T2) {
            subSport = Activity.SUB_SPORT_BIKE_TO_RUN_TRANSITION;
        }

        return {
            :name => name,
            :sport => sport,
            :subSport => subSport
        };
    }

    function scheduleFuelingForStage(stageIndex as Number, nowMs as Number) as Void {
        var kind = _model.stageKind(stageIndex);
        if (kind == _model.STAGE_BIKE || kind == _model.STAGE_RUN) {
            var hydMin = propertyMinutes("hydrationMinutes", 20);
            _nextHydrationAt = hydMin > 0 ? nowMs + (hydMin * 60000) : null;
            var gelMin = propertyMinutes("gelMinutes", 30);
            _nextGelAt = gelMin > 0 ? nowMs + (gelMin * 60000) : null;
        } else {
            _nextHydrationAt = null;
            _nextGelAt = null;
        }
    }

    function onSensor(info as Sensor.Info) as Void {
        if (info != null && !_simDemo) {
            _model.recordHeartRate(info.heartRate);
            _currentPower = info.power;
        }
    }

    function onPosition(info as Position.Info) as Void {
        if (_simDemo) {
            return;
        }
        if (info != null) {
            _location = info.position;
            _locationQuality = info.accuracy;
            if (_session == null || !_session.isRecording() ||
                info.accuracy < Position.QUALITY_POOR || info.position == null) {
                return;
            }

            var stageIndex = _model.currentStageIndex();
            if (_model.isTransitionStage(stageIndex)) {
                return;
            }

            var coordinates = info.position.toDegrees();
            _model.addTrackPoint(stageIndex, coordinates[0].toFloat(), coordinates[1].toFloat());
        }
    }

    function info() as Activity.Info or Null {
        _lastInfo = Activity.getActivityInfo();
        _model.updateLiveTotals(_lastInfo);
        return _lastInfo;
    }

    function propertyMinutes(key as String, fallback as Number) as Number {
        var val = Application.Properties.getValue(key);
        return (val instanceof Lang.Number) ? val : fallback;
    }

    function markStageBoundary(currentStageIndex as Number, nextStageIndex as Number) as Boolean {
        var current = info();
        if (_model.currentStageIndex() != currentStageIndex) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrOutOfOrder) as String;
            return false;
        }
        if (!_model.closeStage(current, currentStageIndex)) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrConsolidate) as String;
            return false;
        }
        if (_session == null) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrNoSession) as String;
            return false;
        }
        if (_session.isRecording() && !_session.stop()) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrStopSession) as String;
            return false;
        }
        if (!_session.save()) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrSaveFit) as String;
            return false;
        }
        _session = null;
        if (nextStageIndex >= 0 && nextStageIndex < _model.stageCount()) {
            if (!startStageSession(nextStageIndex)) {
                return false;
            }
            _lastInfo = Activity.getActivityInfo();
            _model.startStage(nextStageIndex, _lastInfo);
            _simulationSample = 0;
        }
        _lastAutoLapDistance = 0.0;

        var nowMs = (current == null || current.timerTime == null) ? 0 : current.timerTime;
        if (nextStageIndex >= 0 && nextStageIndex < _model.stageCount()) {
            scheduleFuelingForStage(nextStageIndex, nowMs);
        } else {
            _nextHydrationAt = null;
            _nextGelAt = null;
        }
        _lastError = null;
        return true;
    }

    function poll() as Void {
        if (_session == null || !_session.isRecording()) {
            return;
        }

        var current = info();
        if (current == null) {
            return;
        }
        if (_simDemo) {
            handleSimulatorPoll(current);
        } else {
            var elapsedMs = current.timerTime == null ? 0 : current.timerTime;
            _model.recordZoneSample(current.currentHeartRate, elapsedMs);
        }

        if (current.elapsedDistance == null || current.timerTime == null) {
            return;
        }

        var stageIndex = _model.currentStageIndex();
        var interval = autoLapInterval(stageIndex);
        var stageDistance = current.elapsedDistance - _model.stageStartDistance();
        var autoLapAdded = false;
        while (interval > 0 && stageDistance - _lastAutoLapDistance >= interval) {
            if (!_session.addLap()) {
                _lastError = WatchUi.loadResource(Rez.Strings.ErrAutoLap) as String;
                return;
            }
            _lastAutoLapDistance += interval;
            autoLapAdded = true;
        }
        if (autoLapAdded) {
            var prefix = WatchUi.loadResource(Rez.Strings.AlertAutoLap) as String;
            showAlert(
                prefix + " " + (stageDistance / 1000.0).format("%.2f") + " km",
                TriathlonIcons.COLOR_GARMIN_CYAN,
                [new Attention.VibeProfile(70, 450)]
            );
        }

        if (_nextGelAt != null && current.timerTime >= _nextGelAt) {
            var gelMin = propertyMinutes("gelMinutes", 30);
            _nextGelAt = gelMin > 0 ? _nextGelAt + (gelMin * 60000) : null;
            _model.recordGelAlert();
            showAlert(
                WatchUi.loadResource(Rez.Strings.AlertGel) as String,
                TriathlonIcons.COLOR_GEL,
                [new Attention.VibeProfile(85, 650)]
            );
        } else if (_nextHydrationAt != null && current.timerTime >= _nextHydrationAt) {
            var hydMin = propertyMinutes("hydrationMinutes", 20);
            _nextHydrationAt = hydMin > 0 ? _nextHydrationAt + (hydMin * 60000) : null;
            _model.recordHydrationAlert();
            showAlert(
                WatchUi.loadResource(Rez.Strings.AlertHydrate) as String,
                TriathlonIcons.COLOR_HYDRATE,
                [
                    new Attention.VibeProfile(65, 220),
                    new Attention.VibeProfile(0, 150),
                    new Attention.VibeProfile(65, 220)
                ]
            );
        }

        if (System.getTimer() > _alertUntil) {
            _alertText = null;
        }
    }

    (:debug)
    function handleSimulatorPoll(current as Activity.Info) as Void {
        var simulatedHr = currentHeartRate(current);
        _model.recordHeartRate(simulatedHr);
        var elapsedMs = current.timerTime == null ? 0 : current.timerTime;
        _model.recordZoneSample(simulatedHr, elapsedMs);
        recordSimulatedGpsPoint();
        _simulationSample += 1;
    }

    (:release)
    function handleSimulatorPoll(current as Activity.Info) as Void {
    }

    function autoLapInterval(stageIndex as Number) as Number {
        var kind = _model.stageKind(stageIndex);
        var key = null;
        if (kind == _model.STAGE_SWIM) {
            key = "swimAutoLapMeters";
        } else if (kind == _model.STAGE_BIKE) {
            key = "bikeAutoLapMeters";
        } else if (kind == _model.STAGE_RUN) {
            key = "runAutoLapMeters";
        }
        if (key == null) {
            return 0;
        }
        var value = Application.Properties.getValue(key);
        return value == null ? 0 : (value as Number);
    }

    function showAlert(
        message as String,
        color as Number,
        vibe as Array<Attention.VibeProfile> or Null
    ) as Void {
        _alertText = message;
        _alertColor = color;
        _alertUntil = System.getTimer() + 6000;
        if (vibe != null) {
            Attention.vibrate(vibe);
            if (Attention has :playTone) {
                Attention.playTone(Attention.TONE_LAP);
            }
        }
    }

    function finishAndSave() as Boolean {
        if (_session == null) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrNoSession) as String;
            return false;
        }
        var current = info();
        if (!_model.closeStage(current, _model.currentStageIndex())) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrConsolidate) as String;
            return false;
        }
        if (_session.isRecording() && !_session.stop()) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrStopSession) as String;
            return false;
        }
        if (!_session.save()) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrSaveFit) as String;
            return false;
        }
        _session = null;
        _summaryArchiveSaved = _model.saveLatestSummary();
        _lastError = _summaryArchiveSaved ? null :
            WatchUi.loadResource(Rez.Strings.ErrSummaryArchive) as String;
        shutdownSensors();
        return true;
    }

    function shutdownSensors() as Void {
        Position.enableLocationEvents(Position.LOCATION_DISABLE, null);
        Sensor.enableSensorEvents(null);
    }

    function discard() as Boolean {
        if (_session == null) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrNoSession) as String;
            return false;
        }
        if (_session.isRecording() && !_session.stop()) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrStopSession) as String;
            return false;
        }
        if (!_session.discard()) {
            _lastError = WatchUi.loadResource(Rez.Strings.ErrDiscardFit) as String;
            return false;
        }
        _session = null;
        _lastAutoLapDistance = 0.0;
        _nextHydrationAt = null;
        _nextGelAt = null;
        _alertText = null;
        _alertUntil = 0;
        _model.reset();
        _lastError = null;
        return true;
    }

    function isRecording() as Boolean {
        return _session != null && _session.isRecording();
    }

    function summaryArchiveSaved() as Boolean {
        return _summaryArchiveSaved;
    }

    function errorMessage() as String or Null {
        return _lastError;
    }

    function gpsQuality() as Position.Quality {
        if (_simDemo) {
            return Position.QUALITY_GOOD;
        }
        return _locationQuality;
    }

    function simulatorDemoEnabled() as Boolean {
        refreshSimulatorFlag();
        return _simDemo;
    }

    function currentHeartRate(info as Activity.Info or Null) as Number or Null {
        if (_simDemo) {
            return 132 + (_simulationSample % 16);
        }
        return info == null ? null : info.currentHeartRate;
    }

    (:debug)
    function recordSimulatedGpsPoint() as Void {
        var stageIndex = _model.currentStageIndex();
        var track = _model.demoTrackForStage(stageIndex);
        if (track.size() == 0) {
            return;
        }
        var point = track[_simulationSample % track.size()];
        _model.addTrackPoint(stageIndex, point[0], point[1]);
    }

    function currentPower() as Number or Null {
        return _currentPower;
    }

    function location() as Position.Location or Null {
        return _location;
    }

    function alertText() as String or Null {
        return System.getTimer() <= _alertUntil ? _alertText : null;
    }

    function alertColor() as Number {
        return _alertColor;
    }

    function nextFuelInfo(timerMs as Number or Null) as Dictionary or Null {
        if (timerMs == null) {
            return null;
        }
        var hydLeft = _nextHydrationAt == null ? null : (_nextHydrationAt - timerMs);
        var gelLeft = _nextGelAt == null ? null : (_nextGelAt - timerMs);
        if (hydLeft == null && gelLeft == null) {
            return null;
        }
        if (gelLeft != null && (hydLeft == null || gelLeft <= hydLeft)) {
            return {
                :label => WatchUi.loadResource(Rez.Strings.LabelGel) as String,
                :ms => gelLeft < 0 ? 0 : gelLeft,
                :color => TriathlonIcons.COLOR_GEL
            };
        }
        return {
            :label => WatchUi.loadResource(Rez.Strings.LabelHydrate) as String,
            :ms => hydLeft < 0 ? 0 : hydLeft,
            :color => TriathlonIcons.COLOR_HYDRATE
        };
    }
}
