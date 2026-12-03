import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class TriathlonModel {
    const MAX_ROUTE_POINTS = 512;
    const MAX_ARCHIVED_ROUTE_POINTS = 96;
    const LATEST_SUMMARY_STORAGE_KEY = "latestRaceSummaryV1";
    const STAGE_SWIM = 0;
    const STAGE_T1 = 1;
    const STAGE_BIKE = 2;
    const STAGE_T2 = 3;
    const STAGE_RUN = 4;

    const MODE_TRIATHLON = 0;
    const MODE_DUATHLON = 1;
    const MODE_AQUATHLON = 2;

    var _stages as Array<Dictionary>;
    var _targets as Array<Float>;
    var _stageTracks as Array<Array<Array<Float>>>;
    var _zoneSeconds as Array<Number>;
    var _lastZoneSampleTime = 0;
    var _zoneSamplingStarted = false;
    var _startElapsed = 0;
    var _startDistance = 0.0;
    var _stageIndex = 0;
    var _hrSum = 0;
    var _hrCount = 0;
    var _maxHr = 0;
    var _stageHrSum = 0;
    var _stageHrCount = 0;
    var _totalTime = 0;
    var _totalDistance = 0.0;
    var _totalCalories = 0;
    var _trainingEffect = 0.0;
    var _hydrationCount = 0;
    var _gelCount = 0;
    var _summaryRaceLabel as String or Null = null;
    var swimTrack as Array<Array<Float>> = [];
    var bikeTrack as Array<Array<Float>> = [];
    var runTrack as Array<Array<Float>> = [];

    function initialize() {
        _stages = createStages();
        _targets = targetsForRace();
        _stageTracks = emptyTracksForCount(_stages.size());
        _zoneSeconds = [0, 0, 0, 0, 0];
        _lastZoneSampleTime = 0;
        _zoneSamplingStarted = false;
        _summaryRaceLabel = raceLabel();
        clearTracks();
    }

    function raceIndex() as Number {
        var race = Application.Properties.getValue("raceType");
        if (race instanceof Lang.Number) {
            if (race >= 0 && race <= 9) {
                return race;
            }
            return 0;
        }
        if (race instanceof Lang.String) {
            if (race.equals("Sprint")) {
                return 1;
            }
            if (race.equals("Olympic")) {
                return 2;
            }
            if (race.equals("Full")) {
                return 3;
            }
            if (race.equals("Free")) {
                return 4;
            }
            if (race.equals("Duathlon")) {
                return 5;
            }
            if (race.equals("Aquathlon")) {
                return 7;
            }
        }
        return 0;
    }

    function sportMode() as Number {
        var idx = raceIndex();
        if (idx == 5 || idx == 6 || idx == 8) {
            return MODE_DUATHLON;
        }
        if (idx == 7 || idx == 9) {
            return MODE_AQUATHLON;
        }
        return MODE_TRIATHLON;
    }

    function createStages() as Array<Dictionary> {
        var mode = sportMode();
        if (mode == MODE_DUATHLON) {
            return [
                newStage(STAGE_RUN, Rez.Strings.StageRun1, Rez.Strings.RouteRun1),
                newStage(STAGE_T1, Rez.Strings.StageT1, Rez.Strings.StageT1),
                newStage(STAGE_BIKE, Rez.Strings.StageBike, Rez.Strings.RouteBike),
                newStage(STAGE_T2, Rez.Strings.StageT2, Rez.Strings.StageT2),
                newStage(STAGE_RUN, Rez.Strings.StageRun2, Rez.Strings.RouteRun2)
            ];
        }
        if (mode == MODE_AQUATHLON) {
            return [
                newStage(STAGE_SWIM, Rez.Strings.StageSwim, Rez.Strings.RouteSwim),
                newStage(STAGE_T1, Rez.Strings.StageT1, Rez.Strings.StageT1),
                newStage(STAGE_RUN, Rez.Strings.StageRun, Rez.Strings.RouteRun)
            ];
        }
        return [
            newStage(STAGE_SWIM, Rez.Strings.StageSwim, Rez.Strings.RouteSwim),
            newStage(STAGE_T1, Rez.Strings.StageT1, Rez.Strings.StageT1),
            newStage(STAGE_BIKE, Rez.Strings.StageBike, Rez.Strings.RouteBike),
            newStage(STAGE_T2, Rez.Strings.StageT2, Rez.Strings.StageT2),
            newStage(STAGE_RUN, Rez.Strings.StageRun, Rez.Strings.RouteRun)
        ];
    }

    function newStage(kind as Number, nameRes as ResourceId, routeRes as ResourceId) as Dictionary {
        return {
            :kind => kind,
            :name => WatchUi.loadResource(nameRes) as String,
            :routeLabel => WatchUi.loadResource(routeRes) as String,
            :time => 0,
            :distance => 0.0,
            :avgSpeed => 0.0,
            :avgHeartRate => 0
        };
    }

    function emptyTracksForCount(count as Number) as Array<Array<Array<Float>>> {
        var tracks = [] as Array<Array<Array<Float>>>;
        for (var i = 0; i < count; i += 1) {
            tracks.add([] as Array<Array<Float>>);
        }
        return tracks;
    }

    function targetsForRace() as Array<Float> {
        var idx = raceIndex();
        if (idx == 0) {
            return [1900.0, 0.0, 90000.0, 0.0, 21100.0];
        } else if (idx == 1) {
            return [750.0, 0.0, 20000.0, 0.0, 5000.0];
        } else if (idx == 2) {
            return [1500.0, 0.0, 40000.0, 0.0, 10000.0];
        } else if (idx == 3) {
            return [3800.0, 0.0, 180000.0, 0.0, 42200.0];
        } else if (idx == 5) {
            return [5000.0, 0.0, 20000.0, 0.0, 2500.0];
        } else if (idx == 6) {
            return [10000.0, 0.0, 40000.0, 0.0, 5000.0];
        } else if (idx == 7) {
            return [1000.0, 0.0, 5000.0];
        } else if (idx == 8) {
            return [
                propertyDistance("freeRunMeters", 5000.0),
                0.0,
                propertyDistance("freeBikeMeters", 20000.0),
                0.0,
                propertyDistance("freeRun2Meters", 2500.0)
            ];
        } else if (idx == 9) {
            return [
                propertyDistance("freeSwimMeters", 1000.0),
                0.0,
                propertyDistance("freeRunMeters", 5000.0)
            ];
        }
        return [
            propertyDistance("freeSwimMeters", 1900.0),
            0.0,
            propertyDistance("freeBikeMeters", 90000.0),
            0.0,
            propertyDistance("freeRunMeters", 21100.0)
        ];
    }

    function raceLabel() as String {
        var idx = raceIndex();
        if (idx == 1) {
            return "Sprint";
        } else if (idx == 2) {
            return WatchUi.loadResource(Rez.Strings.RaceOlympic) as String;
        } else if (idx == 3) {
            return "Full";
        } else if (idx == 4) {
            return WatchUi.loadResource(Rez.Strings.RaceFree) as String;
        } else if (idx == 5) {
            return WatchUi.loadResource(Rez.Strings.RaceDuathlonSprint) as String;
        } else if (idx == 6) {
            return WatchUi.loadResource(Rez.Strings.RaceDuathlonStd) as String;
        } else if (idx == 7) {
            return WatchUi.loadResource(Rez.Strings.RaceAquathlon) as String;
        } else if (idx == 8) {
            return WatchUi.loadResource(Rez.Strings.RaceDuFree) as String;
        } else if (idx == 9) {
            return WatchUi.loadResource(Rez.Strings.RaceAqFree) as String;
        }
        return "70.3";
    }

    function refreshTargets() as Void {
        var previousCount = _stages.size();
        var nextStages = createStages();
        // Rebuild stage definitions cleanly when race mode changes before start.
        if (nextStages.size() != previousCount ||
            nextStages[0][:kind] != _stages[0][:kind]) {
            _stages = nextStages;
            _stageTracks = emptyTracksForCount(_stages.size());
        }
        _targets = targetsForRace();
        _summaryRaceLabel = raceLabel();
    }

    function stageCount() as Number {
        return _stages.size();
    }

    function stageKind(index as Number) as Number {
        if (index >= 0 && index < _stages.size()) {
            return _stages[index][:kind] as Number;
        }
        return STAGE_SWIM;
    }

    function isTransitionStage(index as Number) as Boolean {
        var kind = stageKind(index);
        return kind == STAGE_T1 || kind == STAGE_T2;
    }

    function activeSportIndices() as Array<Number> {
        var indices = [] as Array<Number>;
        for (var i = 0; i < _stages.size(); i += 1) {
            if (!isTransitionStage(i)) {
                indices.add(i);
            }
        }
        return indices;
    }

    function propertyDistance(key as String, fallback as Float) as Float {
        var value = Application.Properties.getValue(key);
        if (!(value instanceof Lang.Number)) {
            return fallback;
        }
        var distance = value.toFloat();
        if (distance <= 0.0) {
            return fallback;
        }
        var maximum = 100000.0;
        if (key.equals("freeBikeMeters")) {
            maximum = 400000.0;
        } else if (key.equals("freeSwimMeters")) {
            maximum = 10000.0;
        }
        if (distance > maximum) {
            return fallback;
        }
        return distance;
    }

    function startStage(index as Number, info as Activity.Info or Null) as Void {
        _stageIndex = index;
        _stageHrSum = 0;
        _stageHrCount = 0;
        if (info != null) {
            _startElapsed = info.timerTime == null ? 0 : info.timerTime;
            _startDistance = info.elapsedDistance == null ? 0.0 : info.elapsedDistance;
        }
    }

    function closeStage(info as Activity.Info or Null, expectedStageIndex as Number) as Boolean {
        if (info == null || _stageIndex < 0 || _stageIndex >= _stages.size() ||
            expectedStageIndex != _stageIndex) {
            return false;
        }

        var elapsed = info.timerTime == null ? _startElapsed : info.timerTime;
        var distance = info.elapsedDistance == null ? _startDistance : info.elapsedDistance;
        var stageTime = elapsed - _startElapsed;
        var stageDistance = distance - _startDistance;
        if (stageTime < 0) {
            stageTime = 0;
        }
        if (stageDistance < 0) {
            stageDistance = 0.0;
        }

        var stage = _stages[_stageIndex];
        stage[:time] = stageTime;
        stage[:distance] = stageDistance;
        stage[:avgSpeed] = stageTime > 0 ? stageDistance / (stageTime / 1000.0) : 0.0;
        stage[:avgHeartRate] = _stageHrCount == 0 ? 0 : (_stageHrSum / _stageHrCount);
        _totalTime = 0;
        _totalDistance = 0.0;
        for (var i = 0; i < _stages.size(); i += 1) {
            _totalTime += _stages[i][:time] as Number;
            _totalDistance += _stages[i][:distance] as Float;
        }
        updateLiveTotals(info);
        return true;
    }

    function recordHeartRate(value as Number or Null) as Void {
        if (value != null && value > 0) {
            _hrSum += value;
            _hrCount += 1;
            _stageHrSum += value;
            _stageHrCount += 1;
            if (value > _maxHr) {
                _maxHr = value;
            }
        }
    }

    function recordZoneSample(hr as Number or Null, elapsedMs as Number) as Void {
        var z = TriathlonIcons.heartRateZone(hr);
        if (z >= 1 && z <= 5) {
            if (!_zoneSamplingStarted) {
                _zoneSamplingStarted = true;
                _lastZoneSampleTime = elapsedMs;
                return;
            }
            var delta = elapsedMs - _lastZoneSampleTime;
            if (delta > 0) {
                _zoneSeconds[z - 1] += delta / 1000;
            }
            _lastZoneSampleTime = elapsedMs;
        }
    }

    function recordHydrationAlert() as Void {
        _hydrationCount += 1;
    }

    function recordGelAlert() as Void {
        _gelCount += 1;
    }

    function updateLiveTotals(info as Activity.Info or Null) as Void {
        if (info == null) {
            return;
        }
        _totalTime = 0;
        _totalDistance = 0.0;
        for (var i = 0; i < _stages.size(); i += 1) {
            if (i != _stageIndex) {
                _totalTime += _stages[i][:time] as Number;
                _totalDistance += _stages[i][:distance] as Float;
            }
        }
        if (info.timerTime != null) {
            var liveStageTime = info.timerTime - _startElapsed;
            if (liveStageTime > 0) {
                _totalTime += liveStageTime;
            }
        }
        if (info.elapsedDistance != null) {
            var liveStageDistance = info.elapsedDistance - _startDistance;
            if (liveStageDistance > 0.0) {
                _totalDistance += liveStageDistance;
            }
        }
        if (info.calories != null && info.calories > _totalCalories) {
            _totalCalories = info.calories;
        }
        if (info.maxHeartRate != null && info.maxHeartRate > _maxHr) {
            _maxHr = info.maxHeartRate;
        }
        if (info.trainingEffect != null && info.trainingEffect > _trainingEffect) {
            _trainingEffect = info.trainingEffect;
        }
    }

    function resetHeartRate() as Void {
        _hrSum = 0;
        _hrCount = 0;
        _maxHr = 0;
    }

    function reset() as Void {
        _stages = createStages();
        _targets = targetsForRace();
        _summaryRaceLabel = raceLabel();
        resetSessionState();
    }

    function resetSessionState() as Void {
        _zoneSeconds = [0, 0, 0, 0, 0];
        _lastZoneSampleTime = 0;
        _zoneSamplingStarted = false;
        _stageIndex = 0;
        _startElapsed = 0;
        _startDistance = 0.0;
        _totalTime = 0;
        _totalDistance = 0.0;
        _totalCalories = 0;
        _trainingEffect = 0.0;
        _hydrationCount = 0;
        _gelCount = 0;
        _stageHrSum = 0;
        _stageHrCount = 0;
        resetHeartRate();
        clearTracks();
    }

    function hasSavedSummary() as Boolean {
        var stored = Application.Storage.getValue(LATEST_SUMMARY_STORAGE_KEY);
        if (!(stored instanceof Lang.Dictionary)) {
            return false;
        }
        var summary = stored as Dictionary;
        return summary["version"] == 1 &&
            summary["stages"] instanceof Lang.Array &&
            summary["tracks"] instanceof Lang.Array &&
            summary["zones"] instanceof Lang.Array &&
            summary["totals"] instanceof Lang.Dictionary;
    }

    function saveLatestSummary() as Boolean {
        var stageData = [] as Array<Dictionary>;
        for (var i = 0; i < _stages.size(); i += 1) {
            var source = _stages[i];
            stageData.add({
                "kind" => source[:kind] as Number,
                "name" => source[:name] as String,
                "routeLabel" => source[:routeLabel] as String,
                "time" => source[:time] as Number,
                "distance" => source[:distance] as Float,
                "avgSpeed" => source[:avgSpeed] as Float,
                "avgHeartRate" => source[:avgHeartRate] as Number
            });
        }

        var tracks = [] as Array<Array<Number>>;
        for (var i = 0; i < _stageTracks.size(); i += 1) {
            tracks.add(archiveTrack(_stageTracks[i]));
        }

        var zones = [] as Array<Number>;
        for (var i = 0; i < _zoneSeconds.size(); i += 1) {
            zones.add(_zoneSeconds[i]);
        }

        var summary = {
            "version" => 1,
            "race" => raceLabel(),
            "stages" => stageData,
            "tracks" => tracks,
            "zones" => zones,
            "totals" => {
                "time" => _totalTime,
                "distance" => _totalDistance,
                "calories" => _totalCalories,
                "averageHeartRate" => averageHeartRate(),
                "maxHeartRate" => _maxHr,
                "trainingEffect" => trainingEffect(),
                "hydration" => _hydrationCount,
                "gel" => _gelCount
            }
        };

        try {
            Application.Storage.setValue(LATEST_SUMMARY_STORAGE_KEY, summary);
            _summaryRaceLabel = raceLabel();
            return true;
        } catch (e) {
            return false;
        }
    }

    function archiveTrack(track as Array<Array<Float>>) as Array<Number> {
        var archived = [] as Array<Number>;
        var count = track.size();
        if (count > MAX_ARCHIVED_ROUTE_POINTS) {
            count = MAX_ARCHIVED_ROUTE_POINTS;
        }
        for (var i = 0; i < count; i += 1) {
            var sourceIndex = count <= 1 ? 0 :
                ((i * (track.size() - 1)) / (count - 1)).toNumber();
            archived.add((track[sourceIndex][0] * 100000.0).toNumber());
            archived.add((track[sourceIndex][1] * 100000.0).toNumber());
        }
        return archived;
    }

    function restoreLatestSummary() as Boolean {
        var stored = Application.Storage.getValue(LATEST_SUMMARY_STORAGE_KEY);
        if (!(stored instanceof Lang.Dictionary)) {
            return false;
        }
        var summary = stored as Dictionary;
        if (summary["version"] != 1 ||
            !(summary["stages"] instanceof Lang.Array) ||
            !(summary["tracks"] instanceof Lang.Array) ||
            !(summary["zones"] instanceof Lang.Array) ||
            !(summary["totals"] instanceof Lang.Dictionary)) {
            return false;
        }

        var savedStages = summary["stages"] as Array<Dictionary>;
        var savedTracks = summary["tracks"] as Array<Array<Number>>;
        var savedZones = summary["zones"] as Array<Number>;
        var savedTotals = summary["totals"] as Dictionary;
        if (savedStages.size() == 0 || savedStages.size() > 5 ||
            savedTracks.size() != savedStages.size() || savedZones.size() != 5) {
            return false;
        }

        var restoredStages = [] as Array<Dictionary>;
        for (var i = 0; i < savedStages.size(); i += 1) {
            var source = savedStages[i];
            if (!(source["kind"] instanceof Lang.Number) ||
                !(source["name"] instanceof Lang.String) ||
                !(source["routeLabel"] instanceof Lang.String) ||
                !(source["time"] instanceof Lang.Number) ||
                !(source["distance"] instanceof Lang.Float) ||
                !(source["avgSpeed"] instanceof Lang.Float) ||
                !(source["avgHeartRate"] instanceof Lang.Number)) {
                return false;
            }
            restoredStages.add({
                :kind => source["kind"] as Number,
                :name => source["name"] as String,
                :routeLabel => source["routeLabel"] as String,
                :time => source["time"] as Number,
                :distance => source["distance"] as Float,
                :avgSpeed => source["avgSpeed"] as Float,
                :avgHeartRate => source["avgHeartRate"] as Number
            });
        }

        var restoredTracks = [] as Array<Array<Array<Float>>>;
        for (var i = 0; i < savedTracks.size(); i += 1) {
            var stageTrack = [] as Array<Array<Float>>;
            if (savedTracks[i].size() % 2 != 0) {
                return false;
            }
            for (var j = 0; j < savedTracks[i].size(); j += 2) {
                stageTrack.add([
                    savedTracks[i][j].toFloat() / 100000.0,
                    savedTracks[i][j + 1].toFloat() / 100000.0
                ]);
            }
            restoredTracks.add(stageTrack);
        }

        if (!(summary["race"] instanceof Lang.String) ||
            !(savedTotals["time"] instanceof Lang.Number) ||
            !(savedTotals["distance"] instanceof Lang.Float) ||
            !(savedTotals["calories"] instanceof Lang.Number) ||
            !(savedTotals["averageHeartRate"] instanceof Lang.Number) ||
            !(savedTotals["maxHeartRate"] instanceof Lang.Number) ||
            !(savedTotals["trainingEffect"] instanceof Lang.Float) ||
            !(savedTotals["hydration"] instanceof Lang.Number) ||
            !(savedTotals["gel"] instanceof Lang.Number)) {
            return false;
        }

        _stages = restoredStages;
        _stageTracks = restoredTracks;
        _targets = [];
        _stageIndex = 0;
        _summaryRaceLabel = summary["race"] as String;
        _totalTime = savedTotals["time"] as Number;
        _totalDistance = savedTotals["distance"] as Float;
        _totalCalories = savedTotals["calories"] as Number;
        _hrSum = savedTotals["averageHeartRate"] as Number;
        _hrCount = _hrSum > 0 ? 1 : 0;
        _maxHr = savedTotals["maxHeartRate"] as Number;
        _trainingEffect = savedTotals["trainingEffect"] as Float;
        _hydrationCount = savedTotals["hydration"] as Number;
        _gelCount = savedTotals["gel"] as Number;
        _zoneSeconds = savedZones;
        _lastZoneSampleTime = 0;
        _zoneSamplingStarted = false;
        _stageHrSum = 0;
        _stageHrCount = 0;
        _startElapsed = 0;
        _startDistance = 0.0;
        swimTrack = [];
        bikeTrack = [];
        runTrack = [];
        for (var i = 0; i < _stages.size(); i += 1) {
            var kind = _stages[i][:kind] as Number;
            if (kind == STAGE_SWIM) {
                swimTrack = _stageTracks[i];
            } else if (kind == STAGE_BIKE) {
                bikeTrack = _stageTracks[i];
            } else if (kind == STAGE_RUN) {
                runTrack = _stageTracks[i];
            }
        }
        return true;
    }

    function clearTracks() as Void {
        _stageTracks = emptyTracksForCount(_stages.size());
        swimTrack = [];
        bikeTrack = [];
        runTrack = [];
    }

    function addTrackPoint(stageIndex as Number, latitude as Float, longitude as Float) as Void {
        if (stageIndex < 0 || stageIndex >= _stages.size() || isTransitionStage(stageIndex)) {
            return;
        }
        var points = _stageTracks[stageIndex];
        if (points.size() > 0) {
            var previous = points[points.size() - 1];
            if (previous[0] == latitude && previous[1] == longitude) {
                return;
            }
        }
        points = appendBoundedPoint(points, [latitude, longitude]);
        _stageTracks[stageIndex] = points;

        var kind = stageKind(stageIndex);
        if (kind == STAGE_SWIM) {
            swimTrack = points;
        } else if (kind == STAGE_BIKE) {
            bikeTrack = points;
        } else if (kind == STAGE_RUN) {
            runTrack = points;
        }
    }

    function appendBoundedPoint(points as Array<Array<Float>>, point as Array<Float>) as Array<Array<Float>> {
        if (points.size() >= MAX_ROUTE_POINTS) {
            var reduced = [points[0]];
            for (var i = 2; i < points.size() - 1; i += 2) {
                reduced.add(points[i]);
            }
            var last = points[points.size() - 1];
            if (reduced[reduced.size() - 1] != last) {
                reduced.add(last);
            }
            points = reduced;
        }
        points.add(point);
        return points;
    }

    function trackForStage(stageIndex as Number) as Array<Array<Float>> {
        if (stageIndex >= 0 && stageIndex < _stageTracks.size()) {
            return _stageTracks[stageIndex];
        }
        return [];
    }

    (:debug)
    function demoTrackForStage(stageIndex as Number) as Array<Array<Float>> {
        if (isTransitionStage(stageIndex)) {
            return [];
        }
        var kind = stageKind(stageIndex);
        if (kind == STAGE_SWIM) {
            return [
                [-23.5501, -46.6330], [-23.5503, -46.6325], [-23.5508, -46.6322],
                [-23.5510, -46.6315], [-23.5507, -46.6309], [-23.5502, -46.6308],
                [-23.5498, -46.6313], [-23.5497, -46.6320], [-23.5500, -46.6326]
            ];
        }
        if (kind == STAGE_BIKE) {
            return [
                [-23.5501, -46.6330], [-23.5487, -46.6318], [-23.5475, -46.6322],
                [-23.5460, -46.6307], [-23.5445, -46.6311], [-23.5437, -46.6288],
                [-23.5454, -46.6274], [-23.5470, -46.6285], [-23.5486, -46.6277],
                [-23.5500, -46.6292], [-23.5496, -46.6318]
            ];
        }
        return [
            [-23.5501, -46.6330], [-23.5492, -46.6322], [-23.5484, -46.6327],
            [-23.5478, -46.6319], [-23.5480, -46.6308], [-23.5491, -46.6302],
            [-23.5500, -46.6309], [-23.5506, -46.6318], [-23.5504, -46.6325]
        ];
    }

    (:debug)
    function loadDemoTracks() as Void {
        clearTracks();
        var active = activeSportIndices();
        for (var i = 0; i < active.size(); i += 1) {
            var idx = active[i];
            var pts = demoTrackForStage(idx);
            for (var p = 0; p < pts.size(); p += 1) {
                addTrackPoint(idx, pts[p][0] as Float, pts[p][1] as Float);
            }
        }
    }

    function averageHeartRate() as Number {
        return _hrCount == 0 ? 0 : (_hrSum / _hrCount);
    }

    function maxHeartRate() as Number {
        return _maxHr;
    }

    function totalCalories() as Number {
        return _totalCalories;
    }

    function totalDistance() as Float {
        return _totalDistance;
    }

    function trainingEffect() as Float {
        if (_trainingEffect > 0.0) {
            return _trainingEffect;
        }
        var totalZoneSec = 0;
        var weighted = 0.0;
        for (var i = 0; i < 5; i += 1) {
            totalZoneSec += _zoneSeconds[i];
            weighted += _zoneSeconds[i] * ((i + 1) * 0.45);
        }
        if (totalZoneSec == 0) {
            return 0.0;
        }
        var est = (weighted / 1800.0);
        return est > 5.0 ? 5.0 : est;
    }

    function zoneSeconds() as Array<Number> {
        return _zoneSeconds;
    }

    function hydrationCount() as Number {
        return _hydrationCount;
    }

    function gelCount() as Number {
        return _gelCount;
    }

    function stage(index as Number) as Dictionary {
        if (index >= 0 && index < _stages.size()) {
            return _stages[index];
        }
        return newStage(STAGE_SWIM, Rez.Strings.StageSwim, Rez.Strings.RouteSwim);
    }

    function currentStageIndex() as Number {
        return _stageIndex;
    }

    function stageStartTime() as Number {
        return _startElapsed;
    }

    function stageStartDistance() as Float {
        return _startDistance;
    }

    function target(index as Number) as Float {
        if (index >= 0 && index < _targets.size()) {
            return _targets[index];
        }
        return 0.0;
    }

    function totalTime() as Number {
        return _totalTime;
    }

    function summaryRaceLabel() as String {
        return _summaryRaceLabel == null ? raceLabel() : _summaryRaceLabel as String;
    }
}
