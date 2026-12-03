import Toybox.Application;
import Toybox.Timer;
import Toybox.WatchUi;

class TriathlonApp extends Application.AppBase {
    var _model;
    var _machine;
    var _sessionManager;
    var _view;
    var _timer as Timer.Timer or Null = null;

    function initialize() {
        AppBase.initialize();
        _model = new TriathlonModel();
        _machine = new TriathlonStateMachine();
        _sessionManager = new SessionManager(_model);
        _view = new TriathlonView(_model, _machine, _sessionManager);
        _timer = new Timer.Timer();
        _timer.start(method(:onTimer), 1000, true);
    }

    function getInitialView() {
        return [
            _view,
            new TriathlonDelegate(_model, _machine, _sessionManager, _view)
        ];
    }

    function onTimer() as Void {
        _sessionManager.poll();
        WatchUi.requestUpdate();
    }

    function onStop(state) {
        if (_timer != null) {
            _timer.stop();
            _timer = null;
        }
        _sessionManager.shutdownSensors();
    }
}
