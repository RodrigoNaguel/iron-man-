import Toybox.Lang;

class TriathlonStateMachine {
    const PRE_START = 0;
    const SWIM = 1;
    const T1 = 2;
    const BIKE = 3;
    const T2 = 4;
    const RUN = 5;
    const SUMMARY = 6;

    var _state = PRE_START;
    var _stageCount = 5;

    function state() as Number {
        return _state;
    }

    function setStageCount(count as Number) as Void {
        _stageCount = count > 0 ? count : 5;
    }

    function stageCount() as Number {
        return _stageCount;
    }

    function activeStageIndex() as Number {
        if (_state >= 1 && _state <= _stageCount) {
            return _state - 1;
        }
        return -1;
    }

    function isFinalStage() as Boolean {
        return _state == _stageCount;
    }

    function start() as Void {
        _state = 1;
    }

    function advance() as Number {
        var previous = _state;
        if (_state >= 1 && _state < _stageCount) {
            _state += 1;
        } else if (_state == _stageCount) {
            _state = SUMMARY;
        }
        return previous;
    }

    function showSummary() as Void {
        _state = SUMMARY;
    }

    function reset() as Void {
        _state = PRE_START;
    }
}
