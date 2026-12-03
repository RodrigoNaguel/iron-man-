import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Test;
import Toybox.WatchUi;

(:test)
class MockActivityInfo extends Activity.Info {
    function initialize() {
        Info.initialize();
    }
}

(:test)
function testStateMachineFlow(logger as Test.Logger) as Boolean {
    var machine = new TriathlonStateMachine();
    Test.assertEqual(machine.PRE_START, machine.state());

    machine.start();
    Test.assertEqual(machine.SWIM, machine.state());

    Test.assertEqual(machine.SWIM, machine.advance());
    Test.assertEqual(machine.T1, machine.state());
    machine.advance();
    Test.assertEqual(machine.BIKE, machine.state());
    machine.advance();
    Test.assertEqual(machine.T2, machine.state());
    machine.advance();
    Test.assertEqual(machine.RUN, machine.state());
    machine.advance();
    Test.assertEqual(machine.SUMMARY, machine.state());

    machine.reset();
    Test.assertEqual(machine.PRE_START, machine.state());
    return true;
}

(:test)
function testModelStageConsolidationAndSettings(logger as Test.Logger) as Boolean {
    var prevRace = Application.Properties.getValue("raceType");
    var prevFreeSwim = Application.Properties.getValue("freeSwimMeters");
    Application.Properties.setValue("raceType", 0);

    var model = new TriathlonModel();
    Test.assert(model.stage(-1) != null);
    Test.assert(model.stage(99) != null);
    Test.assertEqual(1900.0, model.target(model.STAGE_SWIM));
    Test.assertEqual(90000.0, model.target(model.STAGE_BIKE));
    Test.assertEqual(21100.0, model.target(model.STAGE_RUN));

    Application.Properties.setValue("raceType", 1); // Sprint
    model.refreshTargets();
    Test.assertEqual(750.0, model.target(model.STAGE_SWIM));
    Test.assertEqual(20000.0, model.target(model.STAGE_BIKE));
    Test.assertEqual(5000.0, model.target(model.STAGE_RUN));

    Application.Properties.setValue("freeSwimMeters", -100);
    model.refreshTargets();
    Test.assert(model.target(model.STAGE_SWIM) > 0.0);

    Application.Properties.setValue("raceType", 4);
    model.refreshTargets();
    Test.assertEqual(1900.0, model.target(model.STAGE_SWIM));

    var startInfo = new MockActivityInfo();
    startInfo.timerTime = 0;
    startInfo.elapsedDistance = 0.0;
    model.startStage(model.STAGE_SWIM, startInfo);
    model.recordHeartRate(140);
    model.recordHeartRate(160);

    var endInfo = new MockActivityInfo();
    endInfo.timerTime = 1800000;
    endInfo.elapsedDistance = 750.0;
    endInfo.calories = 320;
    endInfo.maxHeartRate = 172;
    endInfo.trainingEffect = 3.4;
    Test.assert(!model.closeStage(endInfo, model.STAGE_T1));
    Test.assert(model.closeStage(endInfo, model.STAGE_SWIM));

    var swim = model.stage(model.STAGE_SWIM);
    Test.assertEqual(1800000, swim[:time]);
    Test.assertEqual(750.0, swim[:distance]);
    Test.assertEqual(150, swim[:avgHeartRate]);
    Test.assertEqual(150, model.averageHeartRate());
    Test.assertEqual(172, model.maxHeartRate());
    Test.assertEqual(320, model.totalCalories());
    Test.assertEqual(3.4, model.trainingEffect());
    Test.assertEqual(1800000, model.totalTime());

    model.recordHydrationAlert();
    model.recordGelAlert();
    Test.assertEqual(1, model.hydrationCount());
    Test.assertEqual(1, model.gelCount());

    model.recordZoneSample(140, 10000);
    model.recordZoneSample(140, 12000);
    var zones = model.zoneSeconds();
    Test.assert(zones[0] >= 0);

    model.reset();
    Test.assertEqual(0, model.totalTime());
    Test.assertEqual(0, model.averageHeartRate());
    Test.assertEqual(0, model.totalCalories());
    model.addTrackPoint(model.STAGE_T1, -23.5, -46.6);
    Test.assertEqual(0, model.swimTrack.size());
    model.addTrackPoint(model.STAGE_SWIM, -23.5, -46.6);
    model.addTrackPoint(model.STAGE_SWIM, -23.4, -46.5);
    model.addTrackPoint(model.STAGE_BIKE, -23.6, -46.7);
    model.addTrackPoint(model.STAGE_RUN, -23.7, -46.8);
    Test.assertEqual(2, model.swimTrack.size());
    Test.assertEqual(1, model.bikeTrack.size());
    Test.assertEqual(1, model.runTrack.size());
    model.loadDemoTracks();
    Test.assert(model.swimTrack.size() > 1);
    Test.assert(model.bikeTrack.size() > 1);
    Test.assert(model.runTrack.size() > 1);

    Application.Properties.setValue("raceType", prevRace == null ? 0 : prevRace);
    Application.Properties.setValue("freeSwimMeters", prevFreeSwim == null ? 1900 : prevFreeSwim);
    return true;
}

(:test)
function testLatestSummaryArchiveRoundTrip(logger as Test.Logger) as Boolean {
    var storageKey = "latestRaceSummaryV1";
    var previousSummary = Application.Storage.getValue(storageKey);

    var model = new TriathlonModel();
    var startInfo = new MockActivityInfo();
    startInfo.timerTime = 0;
    startInfo.elapsedDistance = 0.0;
    model.startStage(0, startInfo);
    model.recordHeartRate(150);
    model.recordHeartRate(170);
    for (var i = 0; i < 150; i += 1) {
        model.addTrackPoint(
            0,
            -23.5 + (i.toFloat() * 0.0001),
            -46.6 + (i.toFloat() * 0.0001)
        );
    }
    model.stage(1)[:time] = 60000;
    model.stage(3)[:time] = 90000;
    model.recordHydrationAlert();
    model.recordGelAlert();

    var endInfo = new MockActivityInfo();
    endInfo.timerTime = 1800000;
    endInfo.elapsedDistance = 1900.0;
    endInfo.calories = 1200;
    endInfo.maxHeartRate = 180;
    endInfo.trainingEffect = 4.1;
    Test.assert(model.closeStage(endInfo, 0));
    Test.assert(model.saveLatestSummary());

    var restored = new TriathlonModel();
    Test.assert(restored.hasSavedSummary());
    Test.assert(restored.restoreLatestSummary());
    Test.assertEqual(1950000, restored.totalTime());
    Test.assertEqual(1900.0, restored.totalDistance());
    Test.assertEqual(1200, restored.totalCalories());
    Test.assertEqual(160, restored.averageHeartRate());
    Test.assertEqual(60000, restored.stage(1)[:time]);
    Test.assertEqual(90000, restored.stage(3)[:time]);
    Test.assertEqual(96, restored.trackForStage(0).size());
    Test.assert(restored.trackForStage(0)[0][0] > -23.5001);
    Test.assert(restored.trackForStage(0)[0][0] < -23.4999);
    Test.assert(restored.summaryRaceLabel().equals(model.raceLabel()));
    var settingsMenu = new TriathlonSettingsMenu(restored);
    Test.assert(settingsMenu != null);

    if (previousSummary == null) {
        Application.Storage.deleteValue(storageKey);
    } else {
        Application.Storage.setValue(storageKey, previousSummary);
    }
    return true;
}

(:test)
function testViewFormattingMenusAndSessionLifecycle(logger as Test.Logger) as Boolean {
    var model = new TriathlonModel();
    var machine = new TriathlonStateMachine();
    var sessionManager = new SessionManager(model);
    var view = new TriathlonView(model, machine, sessionManager);

    Test.assertEqual("00:00:00", view.formatDuration(null));
    Test.assertEqual("01:01:01", view.formatDuration(3661000));
    Test.assertEqual("05:00", view.pace(1000.0, 300000));
    Test.assertEqual("02:00", view.pacePer100m(100.0, 120000));
    Test.assertEqual("--", view.speedKph(null));
    Test.assertEqual("36.0", view.speedKph(10.0));

    var summary = view.summaryView();
    Test.assertEqual("00:00:00", summary.formatTime(null));
    Test.assertEqual("42:04", summary.formatCompact(2524000));
    Test.assertEqual("05:00 /km", summary.formatPace(1000.0 / 300.0));
    Test.assertEqual("02:00 /100m", summary.formatSwimPace(100.0 / 120.0));
    summary.setPage(2);
    Test.assertEqual(2, summary.page());
    summary.setPage(5);
    Test.assertEqual(0, summary.page());

    // Instantiate native Menu2 menus to ensure icons/strings load cleanly
    var settingsMenu = new TriathlonSettingsMenu(model);
    Test.assert(settingsMenu != null);
    var settingsDelegate = new TriathlonSettingsDelegate(settingsMenu, model);
    Test.assert(settingsDelegate != null);
    var appDelegate = new TriathlonDelegate(model, machine, sessionManager, view);
    Test.assert(appDelegate.onPreviousPage());
    WatchUi.popView(WatchUi.SLIDE_DOWN);
    Test.assert(appDelegate.onMenu());
    WatchUi.popView(WatchUi.SLIDE_DOWN);
    machine.start();
    Test.assert(appDelegate.onMenu());
    WatchUi.popView(WatchUi.SLIDE_DOWN);
    var actionMenu = new TriathlonActionMenu(machine, model);
    Test.assert(actionMenu != null);
    machine.reset();

    sessionManager.shutdownSensors();
    return true;
}

(:test)
function testAppLifecycleInitialization(logger as Test.Logger) as Boolean {
    var app = new TriathlonApp();
    app.initialize();
    var initialViews = app.getInitialView();
    Test.assertEqual(2, initialViews.size());
    app.onStop(null);
    return true;
}

(:test)
function testDemoRoutesAndSummaryPages(logger as Test.Logger) as Boolean {
    var model = new TriathlonModel();
    model.loadDemoTracks();
    Test.assertEqual(9, model.swimTrack.size());
    Test.assertEqual(11, model.bikeTrack.size());
    Test.assertEqual(9, model.runTrack.size());
    model.clearTracks();
    for (var i = 0; i < 600; i += 1) {
        model.addTrackPoint(model.STAGE_RUN, -23.5, -46.6 + (i.toFloat() * 0.00001));
    }

    Test.assert(model.runTrack.size() <= model.MAX_ROUTE_POINTS);
    model.loadDemoTracks();
    var summary = new SummaryView(model);
    summary.setPage(3);
    Test.assertEqual(3, summary.page());
    summary.setPage(5);
    Test.assertEqual(0, summary.page());
    return true;
}

(:test)
function testSimulatorSensorMode(logger as Test.Logger) as Boolean {
    var previous = Application.Properties.getValue("simulatorDemo");
    Application.Properties.setValue("simulatorDemo", 1);
    var model = new TriathlonModel();
    var manager = new SessionManager(model);
    Test.assert(manager.simulatorDemoEnabled());
    Test.assertEqual(Position.QUALITY_GOOD, manager.gpsQuality());
    var hr = manager.currentHeartRate(null);
    Test.assert(hr != null && hr >= 132 && hr <= 147);
    manager.recordSimulatedGpsPoint();
    Test.assertEqual(1, model.swimTrack.size());
    model.startStage(model.STAGE_T1, null);
    manager.recordSimulatedGpsPoint();
    Test.assertEqual(0, model.trackForStage(model.STAGE_T1).size());
    Test.assertEqual(1, model.swimTrack.size());
    Test.assertEqual(0, model.bikeTrack.size());
    Test.assertEqual(0, model.runTrack.size());
    model.startStage(model.STAGE_BIKE, null);
    manager.recordSimulatedGpsPoint();
    Test.assertEqual(1, model.bikeTrack.size());
    model.startStage(model.STAGE_RUN, null);
    manager.recordSimulatedGpsPoint();
    Test.assertEqual(1, model.runTrack.size());
    manager.shutdownSensors();
    Application.Properties.setValue("simulatorDemo", previous == null ? 0 : previous);
    return true;
}

(:test)
function testTransitionAndSaveToSummary(logger as Test.Logger) as Boolean {
    var model = new TriathlonModel();
    var machine = new TriathlonStateMachine();
    var sessionManager = new SessionManager(model);
    var view = new TriathlonView(model, machine, sessionManager);
    var delegate = new TriathlonDelegate(model, machine, sessionManager, view);

    Test.assert(sessionManager.start());
    machine.start();
    Test.assert(delegate.onBack());
    Test.assertEqual(machine.T1, machine.state());

    var actionMenu = new TriathlonActionMenu(machine, model);
    var actionDelegate = new TriathlonActionMenuDelegate(machine, sessionManager, model, view);
    WatchUi.pushView(actionMenu, actionDelegate, WatchUi.SLIDE_UP);
    actionDelegate.onSelect(actionMenu.getItem(2));

    Test.assertEqual(machine.SUMMARY, machine.state());
    Test.assert(!sessionManager.isRecording());
    sessionManager.shutdownSensors();
    return true;
}

(:test)
function testDuathlonAndAquathlonModes(logger as Test.Logger) as Boolean {
    var prevRace = Application.Properties.getValue("raceType");

    // Duathlon Sprint: Run 1 (5km) -> T1 -> Bike (20km) -> T2 -> Run 2 (2.5km)
    Application.Properties.setValue("raceType", 5);
    var duModel = new TriathlonModel();
    Test.assertEqual(duModel.MODE_DUATHLON, duModel.sportMode());
    Test.assertEqual(5, duModel.stageCount());
    Test.assertEqual(duModel.STAGE_RUN, duModel.stageKind(0));
    Test.assertEqual(duModel.STAGE_BIKE, duModel.stageKind(2));
    Test.assertEqual(duModel.STAGE_RUN, duModel.stageKind(4));
    Test.assertEqual(5000.0, duModel.target(0));
    Test.assertEqual(20000.0, duModel.target(2));
    Test.assertEqual(2500.0, duModel.target(4));

    duModel.addTrackPoint(0, -23.51, -46.61);
    duModel.addTrackPoint(4, -23.52, -46.62);
    duModel.addTrackPoint(4, -23.53, -46.63);
    Test.assertEqual(1, duModel.trackForStage(0).size());
    Test.assertEqual(2, duModel.trackForStage(4).size());

    var duManager = new SessionManager(duModel);
    Test.assertEqual(duManager.autoLapInterval(0), duManager.autoLapInterval(4));
    duManager.shutdownSensors();

    // Aquathlon: Swim (1km) -> T1 -> Run (5km)
    Application.Properties.setValue("raceType", 7);
    var aqModel = new TriathlonModel();
    Test.assertEqual(aqModel.MODE_AQUATHLON, aqModel.sportMode());
    Test.assertEqual(3, aqModel.stageCount());
    Test.assertEqual(aqModel.STAGE_SWIM, aqModel.stageKind(0));
    Test.assertEqual(aqModel.STAGE_T1, aqModel.stageKind(1));
    Test.assertEqual(aqModel.STAGE_RUN, aqModel.stageKind(2));
    Test.assertEqual(1000.0, aqModel.target(0));
    Test.assertEqual(5000.0, aqModel.target(2));

    var aqManager = new SessionManager(aqModel);
    var swimFit = aqManager.fitOptionsForStage(0);
    var runFit = aqManager.fitOptionsForStage(2);
    Test.assertEqual(Activity.SPORT_SWIMMING, swimFit[:sport]);
    Test.assertEqual(Activity.SPORT_RUNNING, runFit[:sport]);
    aqManager.shutdownSensors();

    var aqMachine = new TriathlonStateMachine();
    aqMachine.setStageCount(aqModel.stageCount());
    aqMachine.start();
    Test.assert(!aqMachine.isFinalStage());
    aqMachine.advance(); // T1
    aqMachine.advance(); // Run
    Test.assert(aqMachine.isFinalStage());
    aqMachine.advance();
    Test.assertEqual(aqMachine.SUMMARY, aqMachine.state());

    var picker = new RaceTypePickerMenu(aqModel, new TriathlonSettingsMenu(aqModel));
    Test.assert(picker != null);

    Application.Properties.setValue("raceType", prevRace == null ? 0 : prevRace);
    return true;
}
