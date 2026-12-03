import Toybox.Lang;
import Toybox.WatchUi;

class TriathlonDelegate extends WatchUi.BehaviorDelegate {
    var _model as TriathlonModel;
    var _machine as TriathlonStateMachine;
    var _sessionManager as SessionManager;
    var _view as TriathlonView;

    function initialize(
        model as TriathlonModel,
        machine as TriathlonStateMachine,
        sessionManager as SessionManager,
        view as TriathlonView
    ) {
        BehaviorDelegate.initialize();
        _model = model;
        _machine = machine;
        _sessionManager = sessionManager;
        _view = view;
    }

    function onSelect() as Boolean {
        var state = _machine.state();
        if (state == _machine.PRE_START) {
            _model.refreshTargets();
            _machine.setStageCount(_model.stageCount());
            if (_sessionManager.start()) {
                _machine.start();
                _view.setPage(0);
            }
            WatchUi.requestUpdate();
            return true;
        }
        if (state == _machine.SUMMARY) {
            var sv = _view.summaryView();
            sv.setPage(sv.page() + 1);
            WatchUi.requestUpdate();
            return true;
        }
        openActionMenu();
        return true;
    }

    function onMenu() as Boolean {
        var state = _machine.state();
        if (state == _machine.PRE_START) {
            openSettingsMenu();
            return true;
        }
        if (state != _machine.SUMMARY) {
            openActionMenu();
            return true;
        }
        return false;
    }

    function openSettingsMenu() as Void {
        var menu = new TriathlonSettingsMenu(_model);
        WatchUi.pushView(menu, new TriathlonSettingsDelegate(menu, _model), WatchUi.SLIDE_UP);
    }

    function openActionMenu() as Void {
        var menu = new TriathlonActionMenu(_machine, _model);
        WatchUi.pushView(
            menu,
            new TriathlonActionMenuDelegate(_machine, _sessionManager, _model, _view),
            WatchUi.SLIDE_UP
        );
    }

    function onBack() as Boolean {
        var state = _machine.state();
        if (state == _machine.PRE_START || state == _machine.SUMMARY) {
            return false;
        }
        if (_machine.isFinalStage()) {
            openActionMenu();
        } else {
            advanceStage();
        }
        WatchUi.requestUpdate();
        return true;
    }

    function advanceStage() as Void {
        var stageIdx = _machine.activeStageIndex();
        if (stageIdx < 0 || stageIdx >= _machine.stageCount()) {
            return;
        }
        var nextStageIdx = stageIdx + 1;
        if (!_sessionManager.markStageBoundary(stageIdx, nextStageIdx)) {
            return;
        }
        _machine.advance();
        _view.setPage(0);
    }

    function onNextPage() as Boolean {
        var state = _machine.state();
        if (state == _machine.PRE_START) {
            openSettingsMenu();
            return true;
        }
        if (state == _machine.SUMMARY) {
            var sv = _view.summaryView();
            sv.setPage(sv.page() + 1);
        } else {
            _view.setPage(_view.page() + 1);
        }
        WatchUi.requestUpdate();
        return true;
    }

    function onPreviousPage() as Boolean {
        var state = _machine.state();
        if (state == _machine.PRE_START) {
            openSettingsMenu();
            return true;
        }
        if (state == _machine.SUMMARY) {
            var sv = _view.summaryView();
            sv.setPage(sv.page() - 1);
        } else {
            _view.setPage(_view.page() - 1);
        }
        WatchUi.requestUpdate();
        return true;
    }
}
