import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class TriathlonSettingsMenu extends WatchUi.Menu2 {
    var _model as TriathlonModel;

    function initialize(model as TriathlonModel) {
        Menu2.initialize({
            :title => WatchUi.loadResource(Rez.Strings.TriathlonSettings) as String
        });
        _model = model;
        rebuildItems();
    }

    function rebuildItems() as Void {
        while (deleteItem(0)) {
        }
        if (_model.hasSavedSummary()) {
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.MenuLastSummary) as String,
                null,
                :lastSummary,
                null
            ));
        }
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceType) as String,
            raceSummaryText(),
            :raceType,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.HydrationMinutes) as String,
            minutesSummaryText("hydrationMinutes", 20),
            :hydrationMinutes,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.GelMinutes) as String,
            minutesSummaryText("gelMinutes", 30),
            :gelMinutes,
            null
        ));
        if (TriathlonIcons.isDebugBuild()) {
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.SimulatorDemoSensors) as String,
                simulatorDemoSummaryText(),
                :simulatorDemo,
                null
            ));
        }
        var mode = _model.sportMode();
        if (mode != _model.MODE_DUATHLON) {
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.SwimAutoLapMeters) as String,
                autoLapText("swimAutoLapMeters"),
                :swimAutoLap,
                null
            ));
        }
        if (mode != _model.MODE_AQUATHLON) {
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.BikeAutoLapMeters) as String,
                autoLapText("bikeAutoLapMeters"),
                :bikeAutoLap,
                null
            ));
        }
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RunAutoLapMeters) as String,
            autoLapText("runAutoLapMeters"),
            :runAutoLap,
            null
        ));

        var idx = _model.raceIndex();
        if (idx == 4) {
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.FreeSwimMeters) as String,
                distanceText("freeSwimMeters", 1900),
                :freeSwim,
                null
            ));
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.FreeBikeMeters) as String,
                distanceText("freeBikeMeters", 90000),
                :freeBike,
                null
            ));
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.FreeRunMeters) as String,
                distanceText("freeRunMeters", 21100),
                :freeRun,
                null
            ));
        } else if (idx == 8) {
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.FreeRunMeters) as String,
                distanceText("freeRunMeters", 5000),
                :freeRun,
                null
            ));
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.FreeBikeMeters) as String,
                distanceText("freeBikeMeters", 20000),
                :freeBike,
                null
            ));
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.FreeRun2Meters) as String,
                distanceText("freeRun2Meters", 2500),
                :freeRun2,
                null
            ));
        } else if (idx == 9) {
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.FreeSwimMeters) as String,
                distanceText("freeSwimMeters", 1000),
                :freeSwim,
                null
            ));
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.FreeRunMeters) as String,
                distanceText("freeRunMeters", 5000),
                :freeRun,
                null
            ));
        }
    }

    function raceSummaryText() as String {
        _model.refreshTargets();
        var active = _model.activeSportIndices();
        var summary = "";
        for (var i = 0; i < active.size(); i += 1) {
            var stageIdx = active[i];
            var km = _model.target(stageIdx) / 1000.0;
            var txt = _model.stageKind(stageIdx) == _model.STAGE_BIKE ?
                km.format("%.0f") : km.format("%.1f");
            summary += (i > 0 ? "/" : "") + txt;
        }
        return _model.raceLabel() + " (" + summary + " km)";
    }

    function simulatorDemoSummaryText() as String {
        var enabled = Application.Properties.getValue("simulatorDemo");
        return enabled == 1 ?
            WatchUi.loadResource(Rez.Strings.SimulatorDemoOn) as String :
            WatchUi.loadResource(Rez.Strings.SimulatorDemoOff) as String;
    }

    function minutesSummaryText(key as String, fallback as Number) as String {
        var val = Application.Properties.getValue(key);
        var mins = val == null ? fallback : (val as Number);
        if (mins <= 0) {
            return WatchUi.loadResource(Rez.Strings.Off) as String;
        }
        return mins.toString() + " min";
    }

    function autoLapText(key as String) as String {
        var val = Application.Properties.getValue(key);
        if (val == null || (val instanceof Lang.Number && val <= 0)) {
            return WatchUi.loadResource(Rez.Strings.Off) as String;
        }
        var meters = val as Number;
        if (meters >= 1000 && meters % 1000 == 0) {
            return (meters / 1000).toString() + " km";
        }
        return meters.toString() + " m";
    }

    function distanceText(key as String, fallback as Number) as String {
        var val = Application.Properties.getValue(key);
        var meters = val == null ? fallback : (val as Number);
        if (meters >= 1000) {
            return (meters.toFloat() / 1000.0).format("%.1f") + " km";
        }
        return meters.toString() + " m";
    }
}

class TriathlonSettingsDelegate extends WatchUi.Menu2InputDelegate {
    var _menu as TriathlonSettingsMenu;
    var _model as TriathlonModel;

    function initialize(menu as TriathlonSettingsMenu, model as TriathlonModel) {
        Menu2InputDelegate.initialize();
        _menu = menu;
        _model = model;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :lastSummary) {
            if (_model.restoreLatestSummary()) {
                var summaryView = new SummaryView(_model);
                WatchUi.popView(WatchUi.SLIDE_RIGHT);
                WatchUi.pushView(
                    summaryView,
                    new ArchivedSummaryDelegate(summaryView, _model),
                    WatchUi.SLIDE_UP
                );
            } else {
                _menu.rebuildItems();
                WatchUi.requestUpdate();
            }
            return;
        } else if (id == :raceType) {
            var picker = new RaceTypePickerMenu(_model, _menu);
            WatchUi.pushView(picker, new RaceTypePickerDelegate(_model, _menu), WatchUi.SLIDE_LEFT);
            return;
        } else if (id == :hydrationMinutes) {
            cycleProperty("hydrationMinutes", [0, 10, 15, 20, 25, 30], 20);
        } else if (id == :gelMinutes) {
            cycleProperty("gelMinutes", [0, 20, 25, 30, 35, 40, 45, 60], 30);
        } else if (id == :simulatorDemo) {
            var enabled = Application.Properties.getValue("simulatorDemo");
            Application.Properties.setValue("simulatorDemo", enabled == 1 ? 0 : 1);
        } else if (id == :swimAutoLap) {
            cycleProperty("swimAutoLapMeters", [0, 250, 500, 750, 1000, 1500], 500);
        } else if (id == :bikeAutoLap) {
            cycleProperty("bikeAutoLapMeters", [0, 2000, 5000, 10000, 20000], 5000);
        } else if (id == :runAutoLap) {
            cycleProperty("runAutoLapMeters", [0, 500, 1000, 2000, 5000], 1000);
        } else if (id == :freeSwim) {
            cycleProperty("freeSwimMeters", [400, 750, 1000, 1500, 1900, 3000, 3800], 1900);
        } else if (id == :freeBike) {
            cycleProperty("freeBikeMeters", [10000, 20000, 40000, 60000, 90000, 120000, 180000], 90000);
        } else if (id == :freeRun) {
            cycleProperty("freeRunMeters", [2500, 5000, 10000, 15000, 21100, 42200], 21100);
        } else if (id == :freeRun2) {
            cycleProperty("freeRun2Meters", [2500, 5000, 10000, 15000, 21100], 2500);
        }
        _model.refreshTargets();
        _menu.rebuildItems();
        WatchUi.requestUpdate();
    }

    function cycleProperty(key as String, options as Array<Number>, fallback as Number) as Void {
        var current = Application.Properties.getValue(key);
        var val = current == null ? fallback : (current as Number);
        var nextIdx = 0;
        for (var i = 0; i < options.size(); i += 1) {
            if (options[i] == val) {
                nextIdx = (i + 1) % options.size();
                break;
            }
        }
        Application.Properties.setValue(key, options[nextIdx]);
    }

    function onBack() as Void {
        _model.refreshTargets();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}

class RaceTypePickerMenu extends WatchUi.Menu2 {
    function initialize(model as TriathlonModel, parentMenu as TriathlonSettingsMenu) {
        Menu2.initialize({
            :title => WatchUi.loadResource(Rez.Strings.RaceType) as String
        });
        addItem(new WatchUi.MenuItem("70.3", "1.9 / 90 / 21.1 km", 0, null));
        addItem(new WatchUi.MenuItem("Sprint", "0.75 / 20 / 5 km", 1, null));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceOlympic) as String,
            "1.5 / 40 / 10 km",
            2,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceFull) as String,
            "3.8 / 180 / 42.2 km",
            3,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceDuathlonSprint) as String,
            "5 / 20 / 2.5 km",
            5,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceDuathlonStd) as String,
            "10 / 40 / 5 km",
            6,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceAquathlon) as String,
            "1.0 / 5.0 km",
            7,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceTriFree) as String,
            WatchUi.loadResource(Rez.Strings.SettingsSubtitle) as String,
            4,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceDuFree) as String,
            WatchUi.loadResource(Rez.Strings.SettingsSubtitle) as String,
            8,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.RaceAqFree) as String,
            WatchUi.loadResource(Rez.Strings.SettingsSubtitle) as String,
            9,
            null
        ));
        var focusMap = [0, 1, 2, 3, 7, 4, 5, 6, 8, 9];
        var idx = model.raceIndex();
        setFocus(idx >= 0 && idx < focusMap.size() ? focusMap[idx] : 0);
    }
}

class RaceTypePickerDelegate extends WatchUi.Menu2InputDelegate {
    var _model as TriathlonModel;
    var _parentMenu as TriathlonSettingsMenu;

    function initialize(model as TriathlonModel, parentMenu as TriathlonSettingsMenu) {
        Menu2InputDelegate.initialize();
        _model = model;
        _parentMenu = parentMenu;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var idx = item.getId() as Number;
        Application.Properties.setValue("raceType", idx);
        _model.refreshTargets();
        _parentMenu.rebuildItems();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }

    function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}

class TriathlonActionMenu extends WatchUi.Menu2 {
    function initialize(machine as TriathlonStateMachine, model as TriathlonModel) {
        Menu2.initialize({
            :title => WatchUi.loadResource(Rez.Strings.MenuOptions) as String
        });
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuResume) as String,
            null,
            :resume,
            null
        ));

        var currentIdx = machine.activeStageIndex();
        var nextIdx = currentIdx + 1;
        if (currentIdx >= 0 && nextIdx < model.stageCount()) {
            var nextStage = model.stage(nextIdx);
            addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.MenuNextLeg) as String,
                nextStage[:name] as String,
                :nextLeg,
                null
            ));
        }

        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuSave) as String,
            null,
            :save,
            null
        ));
        addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuDiscard) as String,
            null,
            :discard,
            null
        ));
    }
}

class TriathlonActionMenuDelegate extends WatchUi.Menu2InputDelegate {
    var _machine as TriathlonStateMachine;
    var _sessionManager as SessionManager;
    var _model as TriathlonModel;
    var _view as TriathlonView;

    function initialize(
        machine as TriathlonStateMachine,
        sessionManager as SessionManager,
        model as TriathlonModel,
        view as TriathlonView
    ) {
        Menu2InputDelegate.initialize();
        _machine = machine;
        _sessionManager = sessionManager;
        _model = model;
        _view = view;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :resume) {
            WatchUi.requestUpdate();
            return;
        } else if (id == :nextLeg) {
            var stageIdx = _machine.activeStageIndex();
            var nextStageIdx = stageIdx + 1;
            if (stageIdx >= 0 && nextStageIdx < _machine.stageCount()) {
                if (_sessionManager.markStageBoundary(stageIdx, nextStageIdx)) {
                    _machine.advance();
                    _view.setPage(0);
                }
            }
        } else if (id == :save) {
            if (_sessionManager.finishAndSave()) {
                _machine.showSummary();
                _view.summaryView().setArchiveWarning(!_sessionManager.summaryArchiveSaved());
            }
        } else if (id == :discard) {
            if (_sessionManager.discard()) {
                _machine.reset();
                _view.setPage(0);
            }
        }
        WatchUi.requestUpdate();
    }

    function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}
