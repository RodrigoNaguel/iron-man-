import Toybox.Activity;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

class TriathlonView extends WatchUi.View {
    var _model as TriathlonModel;
    var _machine as TriathlonStateMachine;
    var _sessionManager as SessionManager;
    var _summaryView as SummaryView;
    var _page = 0;

    var _fontBigNum as Graphics.FontType;
    var _fontHeroNum as Graphics.FontType;
    var _fontMedNum as Graphics.FontType;
    var _fontMetric as Graphics.FontType;
    var _fontLabel as Graphics.FontType;
    var _fontTitle as Graphics.FontType;
    var _fontPreview as Graphics.FontType;

    function initialize(model as TriathlonModel, machine as TriathlonStateMachine, sessionManager as SessionManager) {
        View.initialize();
        _model = model;
        _machine = machine;
        _sessionManager = sessionManager;
        _summaryView = new SummaryView(model);

        _fontBigNum = resolveFont(["RobotoCondensedBold", "BionicBold", "RobotoRegular"], 60, Graphics.FONT_NUMBER_HOT);
        _fontHeroNum = resolveFont(["RobotoCondensedBold", "BionicBold", "RobotoRegular"], 48, Graphics.FONT_NUMBER_MEDIUM);
        _fontMedNum = resolveFont(["RobotoCondensedBold", "RobotoRegular"], 42, Graphics.FONT_NUMBER_MILD);
        _fontMetric = resolveFont(["RobotoCondensedBold", "RobotoRegular"], 34, Graphics.FONT_NUMBER_MILD);
        _fontLabel = resolveFont(["RobotoCondensedRegular", "RobotoRegular"], 20, Graphics.FONT_XTINY);
        _fontTitle = resolveFont(["RobotoCondensedBold", "RobotoRegular"], 24, Graphics.FONT_SMALL);
        _fontPreview = resolveFont(["RobotoCondensedBold", "RobotoRegular"], 34, Graphics.FONT_MEDIUM);
    }

    function resolveFont(faces as Array<String>, size as Number, fallback as Graphics.FontDefinition) as Graphics.FontType {
        if (Graphics has :getVectorFont) {
            var font = Graphics.getVectorFont({ :face => faces, :size => size });
            if (font != null) {
                return font;
            }
        }
        return fallback;
    }

    function setPage(page as Number) as Void {
        _page = (page + 3) % 3;
    }

    function page() as Number {
        return _page;
    }

    function summaryView() as SummaryView {
        return _summaryView;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var state = _machine.state();
        if (state == _machine.SUMMARY) {
            _summaryView.onUpdate(dc);
            return;
        }

        var info = _sessionManager.info();
        var stageIdx = _machine.activeStageIndex();
        if (state == _machine.PRE_START || stageIdx < 0) {
            drawPreStart(dc, info);
            return;
        }
        if (_model.isTransitionStage(stageIdx)) {
            drawTransition(dc, info, stageIdx);
            return;
        }
        drawSportPage(dc, info, stageIdx);
    }

    function drawPreStart(dc as Graphics.Dc, info as Activity.Info or Null) as Void {
        var w = dc.getWidth();
        var cx = w / 2;

        // Race pill sized cleanly for Triathlon, Duathlon, and Aquathlon labels
        var raceText = _model.raceLabel();
        var textW = dc.getTextWidthInPixels(raceText, _fontTitle);
        var pillW = textW + 38;
        if (pillW < 136) {
            pillW = 136;
        }
        if (pillW > 268) {
            pillW = 268;
        }
        dc.setColor(0x132636, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - (pillW / 2), 62, pillW, 44, 22);
        dc.setColor(TriathlonIcons.COLOR_GARMIN_CYAN, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(cx - (pillW / 2), 62, pillW, 44, 22);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 70, _fontTitle, raceText, Graphics.TEXT_JUSTIFY_CENTER);

        // Dynamic sport leg previews (2 legs for Aquathlon, 3 legs for Triathlon/Duathlon)
        var active = _model.activeSportIndices();
        if (active.size() == 2) {
            drawLegPreview(dc, cx - 68, 144, active[0]);
            drawLegPreview(dc, cx + 68, 144, active[1]);
        } else {
            drawLegPreview(dc, cx - 98, 144, active[0]);
            drawLegPreview(dc, cx, 144, active[1]);
            drawLegPreview(dc, cx + 98, 144, active[2]);
        }

        dc.setColor(0x282828, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(45, 232, w - 45, 232);

        var statusText = gpsStatusText();
        if (_sessionManager.simulatorDemoEnabled()) {
            statusText += "  SIM";
        }
        drawStatusRow(dc, cx, 246, statusText, Graphics.FONT_SMALL, gpsRingColor(), Graphics.COLOR_WHITE);

        var hr = _sessionManager.currentHeartRate(info);
        var hrText = hr == null ? "-- bpm" : hr.toString() + " bpm";
        drawStatusRow(dc, cx, 282, hrText, Graphics.FONT_XTINY, 0xFF4444, Graphics.COLOR_LT_GRAY);

        dc.setColor(TriathlonIcons.COLOR_GARMIN_CYAN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 326, _fontLabel,
            WatchUi.loadResource(Rez.Strings.ConfigureHint) as String,
            Graphics.TEXT_JUSTIFY_CENTER);

        var error = _sessionManager.errorMessage();
        if (error != null) {
            drawToast(dc, error, Graphics.COLOR_RED);
        }
    }

    function drawStatusRow(
        dc as Graphics.Dc,
        cx as Number,
        y as Number,
        text as String,
        font as Graphics.FontType,
        dotColor as Number,
        textColor as Number
    ) as Void {
        var tw = dc.getTextWidthInPixels(text, font);
        var fh = dc.getFontHeight(font);
        var dotR = 5;
        var gap = 10;
        var totalW = (dotR * 2) + gap + tw;
        var startX = cx - (totalW / 2);
        dc.setColor(dotColor, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(startX + dotR, y + (fh / 2), dotR);
        dc.setColor(textColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + (dotR * 2) + gap, y, font, text, Graphics.TEXT_JUSTIFY_LEFT);
    }

    function drawLegPreview(dc as Graphics.Dc, x as Number, y as Number, stageIdx as Number) as Void {
        var kind = _model.stageKind(stageIdx);
        var km = _model.target(stageIdx) / 1000.0;
        var kmText = kind == _model.STAGE_BIKE ? km.format("%.0f") : km.format("%.1f");
        TriathlonIcons.drawStageIcon(dc, kind, x, y);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y + 32, _fontPreview, kmText, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y + 64, _fontLabel, "km", Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawTransition(dc as Graphics.Dc, info as Activity.Info or Null, stageIdx as Number) as Void {
        var cx = dc.getWidth() / 2;
        var fromKind = stageIdx > 0 ? _model.stageKind(stageIdx - 1) : _model.STAGE_SWIM;
        var toKind = stageIdx + 1 < _model.stageCount() ? _model.stageKind(stageIdx + 1) : _model.STAGE_RUN;
        TriathlonIcons.drawTransitionSequence(dc, fromKind, toKind, cx, 48);

        var transitionNumber = _model.stageKind(stageIdx) == _model.STAGE_T1 ? "1" : "2";
        var transitionTitle =
            (WatchUi.loadResource(Rez.Strings.LabelTransition) as String) + " " + transitionNumber;
        dc.setColor(TriathlonIcons.COLOR_TRANSITION, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 84, _fontLabel, transitionTitle, Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            106,
            _fontBigNum,
            formatCompactDuration(currentStageElapsed(info)),
            Graphics.TEXT_JUSTIFY_CENTER
        );
        drawHeartRateRow(dc, cx, info, 180);

        var totalMs = (info == null || info.timerTime == null) ? 0 : info.timerTime;
        dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(50, 240, dc.getWidth() - 50, 240);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 250, _fontLabel,
            WatchUi.loadResource(Rez.Strings.LabelTotalTime) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 274, _fontMedNum, formatDuration(totalMs), Graphics.TEXT_JUSTIFY_CENTER);

        drawActiveOverlays(dc);
    }

    function drawSportPage(dc as Graphics.Dc, info as Activity.Info or Null, stageIdx as Number) as Void {
        var cx = dc.getWidth() / 2;
        var kind = _model.stageKind(stageIdx);
        var color = TriathlonIcons.stageColor(kind);

        var distance = currentStageDistance(info);
        var target = _model.target(stageIdx);
        drawProgressArc(dc, distance, target, color);
        TriathlonIcons.drawPageDots(dc, _page, 3);

        if (info == null) {
            TriathlonIcons.drawStageIcon(dc, kind, cx, 64);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, 118, Graphics.FONT_SMALL,
                WatchUi.loadResource(Rez.Strings.WaitingSensors) as String,
                Graphics.TEXT_JUSTIFY_CENTER);
            drawActiveOverlays(dc);
            return;
        }

        var elapsed = currentStageElapsed(info);
        if (_page == 0) {
            drawRacePrimaryScreen(dc, info, stageIdx, kind, color, elapsed, distance);
        } else {
            drawSecondarySportHeader(dc, cx, stageIdx, kind, color);
            if (_page == 1) {
                drawSensorGrid(dc, info, kind);
            } else {
                drawTargetGrid(dc, info, distance, target, color);
            }
        }

        drawActiveOverlays(dc);
    }

    function drawProgressArc(dc as Graphics.Dc, distance as Float, target as Float, color as Number) as Void {
        var cx = dc.getWidth() / 2;
        var r = cx - 4;
        dc.setPenWidth(4);
        dc.setColor(0x181818, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cx, r);
        if (target > 0.0 && distance > 0.0) {
            var ratio = distance / target;
            if (ratio > 1.0) {
                ratio = 1.0;
            }
            var sweep = (ratio * 360.0).toNumber();
            if (sweep > 0) {
                var endAngle = (90 - sweep + 360) % 360;
                dc.setColor(color, Graphics.COLOR_TRANSPARENT);
                dc.drawArc(cx, cx, r, Graphics.ARC_CLOCKWISE, 90, endAngle);
            }
        }
        dc.setPenWidth(1);
    }

    function drawSecondarySportHeader(
        dc as Graphics.Dc,
        cx as Number,
        stageIdx as Number,
        kind as Number,
        color as Number
    ) as Void {
        var title = stageTitle(stageIdx);
        var titleW = dc.getTextWidthInPixels(title, _fontTitle);
        var iconCellWidth = 42;
        var headerGap = 8;
        var headerStart = cx - ((iconCellWidth + headerGap + titleW) / 2);
        TriathlonIcons.drawStageIcon(dc, kind, headerStart + (iconCellWidth / 2), 40);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(headerStart + iconCellWidth + headerGap, 28, _fontTitle, title, Graphics.TEXT_JUSTIFY_LEFT);
    }

    function drawRacePrimaryScreen(
        dc as Graphics.Dc,
        info as Activity.Info,
        stageIdx as Number,
        kind as Number,
        color as Number,
        elapsed as Number,
        distance as Float
    ) as Void {
        var cx = dc.getWidth() / 2;

        // Compact colored header title to maximize space for large race numbers
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 20, _fontTitle, stageTitle(stageIdx), Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 50, _fontLabel,
            WatchUi.loadResource(Rez.Strings.LabelStageTime) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 70, _fontBigNum, formatCompactDuration(elapsed), Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(36, 138, dc.getWidth() - 36, 138);
        dc.drawLine(cx, 144, cx, 248);

        var leftLabelRes = Rez.Strings.LabelDistance;
        var leftValue = "";
        var leftUnit = "";
        var rightLabelRes = Rez.Strings.LabelPace;
        var rightValue = "";
        var rightUnit = "";
        var footerText = "";

        if (kind == _model.STAGE_SWIM) {
            leftLabelRes = Rez.Strings.LabelDistance;
            leftValue = (distance / 1000.0).format("%.2f");
            leftUnit = "km";
            rightLabelRes = Rez.Strings.LabelPace;
            rightValue = pacePer100m(distance, elapsed);
            rightUnit = "/100m";
            footerText = (WatchUi.loadResource(Rez.Strings.LabelAvgPace) as String) + " " +
                pace(distance, elapsed) + " /km";
        } else if (kind == _model.STAGE_BIKE) {
            leftLabelRes = Rez.Strings.LabelSpeed;
            leftValue = speedKph(info.currentSpeed);
            leftUnit = "km/h";
            rightLabelRes = Rez.Strings.LabelDistance;
            rightValue = (distance / 1000.0).format("%.1f");
            rightUnit = "km";
            var power = _sessionManager.currentPower();
            var bikeCadence = info.currentCadence;
            var powerText = power == null ? "-- W" : power.toString() + " W";
            var cadenceText = bikeCadence == null ? "-- rpm" : bikeCadence.toString() + " rpm";
            footerText = powerText + "  •  " + cadenceText;
        } else {
            var instantPace = info.currentSpeed != null && info.currentSpeed > 0.2 ?
                paceFromSpeed(info.currentSpeed) : pace(distance, elapsed);
            leftLabelRes = Rez.Strings.LabelPace;
            leftValue = instantPace;
            leftUnit = "/km";
            rightLabelRes = Rez.Strings.LabelDistance;
            rightValue = (distance / 1000.0).format("%.2f");
            rightUnit = "km";
            var runCadence = info.currentCadence;
            var cadenceText = runCadence == null ? "-- spm" : runCadence.toString() + " spm";
            footerText = cadenceText + "  •  " + pace(distance, elapsed) + " /km";
        }

        drawMetricColumn(dc, cx - 86, 144, WatchUi.loadResource(leftLabelRes) as String, leftValue, leftUnit, Graphics.COLOR_WHITE);
        drawMetricColumn(dc, cx + 86, 144, WatchUi.loadResource(rightLabelRes) as String, rightValue, rightUnit, color);

        dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(48, 254, dc.getWidth() - 48, 254);

        drawHeartRateRow(dc, cx, info, 260);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 320, _fontLabel, footerText, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawMetricColumn(
        dc as Graphics.Dc,
        cx as Number,
        y as Number,
        label as String,
        value as String,
        unit as String,
        valColor as Number
    ) as Void {
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, _fontLabel, label, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(valColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y + 22, _fontHeroNum, value, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y + 76, Graphics.FONT_XTINY, unit, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawHeartRateRow(
        dc as Graphics.Dc,
        cx as Number,
        info as Activity.Info or Null,
        textY as Number
    ) as Void {
        var hr = _sessionManager.currentHeartRate(info);
        var value = hr == null ? "--" : hr.toString();
        var bpmWidth = dc.getTextWidthInPixels("bpm", Graphics.FONT_XTINY);
        var valueWidth = dc.getTextWidthInPixels(value, _fontMedNum);
        var totalW = 20 + 8 + valueWidth + 6 + bpmWidth;
        var startX = cx - (totalW / 2);
        var color = TriathlonIcons.zoneColor(TriathlonIcons.heartRateZone(hr));
        var numberHeight = dc.getFontHeight(_fontMedNum);
        var bpmHeight = dc.getFontHeight(Graphics.FONT_XTINY);
        TriathlonIcons.drawHeart(dc, startX + 10, textY + (numberHeight / 2) - 2, color);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + 28, textY, _fontMedNum, value, Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + 34 + valueWidth, textY + numberHeight - bpmHeight - 4, Graphics.FONT_XTINY,
            "bpm", Graphics.TEXT_JUSTIFY_LEFT);
    }

    function drawSensorGrid(dc as Graphics.Dc, info as Activity.Info, kind as Number) as Void {
        var cx = dc.getWidth() / 2;
        var hr = _sessionManager.currentHeartRate(info);
        var hrZone = TriathlonIcons.heartRateZone(hr);
        var zoneColor = TriathlonIcons.zoneColor(hrZone);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 78, _fontLabel,
            WatchUi.loadResource(Rez.Strings.LabelHeartRate) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(zoneColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 100, _fontBigNum, hr == null ? "--" : hr.toString(), Graphics.TEXT_JUSTIFY_CENTER);

        drawHrZoneBar(dc, cx, 174, hrZone);

        dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(36, 198, dc.getWidth() - 36, 198);
        dc.drawLine(cx, 206, cx, 304);

        var te = _model.trainingEffect();
        var teStr = te <= 0.0 ? "--" : te.format("%.1f");
        if (kind == _model.STAGE_BIKE) {
            var power = _sessionManager.currentPower();
            drawMetricColumn(
                dc,
                cx - 82,
                206,
                WatchUi.loadResource(Rez.Strings.LabelCadence) as String,
                info.currentCadence == null ? "--" : info.currentCadence.toString(),
                "rpm",
                Graphics.COLOR_WHITE
            );
            drawMetricColumn(
                dc,
                cx + 82,
                206,
                WatchUi.loadResource(Rez.Strings.LabelPower) as String,
                power == null ? "--" : power.toString(),
                "W",
                Graphics.COLOR_WHITE
            );

            dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(65, 312, dc.getWidth() - 65, 312);
            dc.setColor(TriathlonIcons.trainingEffectColor(te), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, 322, _fontLabel,
                (WatchUi.loadResource(Rez.Strings.LabelTe) as String) + "  " + teStr,
                Graphics.TEXT_JUSTIFY_CENTER);
        } else {
            drawMetricColumn(
                dc,
                cx - 82,
                206,
                WatchUi.loadResource(Rez.Strings.LabelCadence) as String,
                info.currentCadence == null ? "--" : info.currentCadence.toString(),
                "spm",
                Graphics.COLOR_WHITE
            );
            drawMetricColumn(
                dc,
                cx + 82,
                206,
                WatchUi.loadResource(Rez.Strings.LabelTe) as String,
                teStr,
                te > 0.0 ? TriathlonIcons.trainingEffectLabel(te) : "",
                TriathlonIcons.trainingEffectColor(te)
            );
        }
    }

    function drawTargetGrid(
        dc as Graphics.Dc,
        info as Activity.Info,
        distance as Float,
        target as Float,
        color as Number
    ) as Void {
        var cx = dc.getWidth() / 2;
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 78, _fontLabel,
            WatchUi.loadResource(Rez.Strings.LabelTotalTime) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 102, _fontBigNum, formatCompactDuration(info.timerTime), Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(36, 188, dc.getWidth() - 36, 188);
        dc.drawLine(cx, 198, cx, 304);

        var pct = target <= 0.0 ? "--" : ((distance / target) * 100.0).format("%.0f") + "%";
        drawMetricColumn(
            dc,
            cx - 82,
            200,
            WatchUi.loadResource(Rez.Strings.LabelProgress) as String,
            pct,
            (distance / 1000.0).format("%.1f") + "/" + (target / 1000.0).format("%.1f") + " km",
            color
        );
        drawMetricColumn(
            dc,
            cx + 82,
            200,
            WatchUi.loadResource(Rez.Strings.LabelAltitude) as String,
            info.altitude == null ? "--" : info.altitude.format("%.0f"),
            "m",
            Graphics.COLOR_WHITE
        );

        var fuel = _sessionManager.nextFuelInfo(info.timerTime);
        if (fuel != null) {
            dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(65, 312, dc.getWidth() - 65, 312);
            dc.setColor(fuel[:color] as Number, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, 322, _fontLabel,
                (fuel[:label] as String) + "  " + formatCompactDuration(fuel[:ms] as Number),
                Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    function drawHrZoneBar(dc as Graphics.Dc, cx as Number, y as Number, activeZone as Number) as Void {
        var segW = 46;
        var gap = 5;
        var totalW = (segW * 5) + (gap * 4);
        var x = cx - (totalW / 2);
        for (var i = 0; i < 5; i += 1) {
            var h = (i + 1 == activeZone) ? 11 : 6;
            var segY = y + (11 - h) / 2;
            dc.setColor(
                i + 1 == activeZone ? TriathlonIcons.zoneColor(i + 1) : 0x2C2C2C,
                Graphics.COLOR_TRANSPARENT
            );
            dc.fillRoundedRectangle(x + i * (segW + gap), segY, segW, h, 3);
        }
    }

    function drawActiveOverlays(dc as Graphics.Dc) as Void {
        var alert = _sessionManager.alertText();
        if (alert != null) {
            drawToast(dc, alert, _sessionManager.alertColor());
            return;
        }
        var error = _sessionManager.errorMessage();
        if (error != null) {
            drawToast(dc, error, Graphics.COLOR_RED);
        }
    }

    function drawToast(dc as Graphics.Dc, text as String, color as Number) as Void {
        var cx = dc.getWidth() / 2;
        var boxW = 286;
        var boxH = 40;
        var x = cx - (boxW / 2);
        var y = 304;
        dc.setColor(0x111820, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, boxW, boxH, 20);
        dc.setPenWidth(2);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(x, y, boxW, boxH, 20);
        dc.setPenWidth(1);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y + 8, Graphics.FONT_XTINY, text, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function currentStageElapsed(info as Activity.Info or Null) as Number {
        if (info == null || info.timerTime == null) {
            return 0;
        }
        return info.timerTime - _model.stageStartTime();
    }

    function currentStageDistance(info as Activity.Info or Null) as Float {
        if (info == null || info.elapsedDistance == null) {
            return 0.0;
        }
        return info.elapsedDistance - _model.stageStartDistance();
    }

    function speedKph(speed as Float or Null) as String {
        return speed == null ? "--" : (speed * 3.6).format("%.1f");
    }

    function paceForMeters(distance as Float, milliseconds as Number, meters as Float) as String {
        if (distance <= 0.0 || milliseconds <= 0) {
            return "--:--";
        }
        var totalSeconds = ((milliseconds / 1000.0) * meters / distance).toNumber();
        var minutes = totalSeconds / 60;
        var remainder = totalSeconds % 60;
        return twoDigits(minutes) + ":" + twoDigits(remainder);
    }

    function pace(distance as Float, milliseconds as Number) as String {
        return paceForMeters(distance, milliseconds, 1000.0);
    }

    function pacePer100m(distance as Float, milliseconds as Number) as String {
        return paceForMeters(distance, milliseconds, 100.0);
    }

    function paceFromSpeed(speed as Float or Null) as String {
        if (speed == null || speed <= 0.0) {
            return "--:--";
        }
        var totalSeconds = (1000.0 / speed).toNumber();
        return twoDigits(totalSeconds / 60) + ":" + twoDigits(totalSeconds % 60);
    }

    function formatDuration(milliseconds as Number or Null) as String {
        if (milliseconds == null || milliseconds < 0) {
            return "00:00:00";
        }
        var seconds = (milliseconds / 1000).toNumber();
        var hours = (seconds / 3600).toNumber();
        var minutes = ((seconds % 3600) / 60).toNumber();
        var remainder = seconds % 60;
        return twoDigits(hours) + ":" + twoDigits(minutes) + ":" + twoDigits(remainder);
    }

    function formatCompactDuration(milliseconds as Number or Null) as String {
        if (milliseconds == null || milliseconds < 0) {
            return "00:00";
        }
        var seconds = (milliseconds / 1000).toNumber();
        var hours = (seconds / 3600).toNumber();
        var minutes = ((seconds % 3600) / 60).toNumber();
        var remainder = seconds % 60;
        if (hours > 0) {
            return hours.toString() + ":" + twoDigits(minutes) + ":" + twoDigits(remainder);
        }
        return twoDigits(minutes) + ":" + twoDigits(remainder);
    }

    function twoDigits(value as Number) as String {
        return value < 10 ? "0" + value.toString() : value.toString();
    }

    function stageTitle(stageIndex as Number) as String {
        if (stageIndex >= 0 && stageIndex < _model.stageCount()) {
            return _model.stage(stageIndex)[:name] as String;
        }
        return "";
    }

    function gpsRingColor() as Number {
        var quality = _sessionManager.gpsQuality();
        if (quality == Position.QUALITY_GOOD) {
            return 0x00DD55;
        }
        if (quality == Position.QUALITY_USABLE) {
            return 0xFFBB00;
        }
        return 0xFF3322;
    }

    function gpsStatusText() as String {
        var quality = _sessionManager.gpsQuality();
        if (quality == Position.QUALITY_GOOD) {
            return WatchUi.loadResource(Rez.Strings.GpsReady) as String;
        }
        if (quality == Position.QUALITY_USABLE || quality == Position.QUALITY_POOR) {
            return WatchUi.loadResource(Rez.Strings.GpsWeak) as String;
        }
        return WatchUi.loadResource(Rez.Strings.GpsWait) as String;
    }
}
