import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

class SummaryView extends WatchUi.View {
    var _model as TriathlonModel;
    var _page = 0;
    var _archiveWarning = false;

    var _fontHero as Graphics.FontType;
    var _fontSplit as Graphics.FontType;
    var _fontLabel as Graphics.FontType;

    function initialize(model as TriathlonModel) {
        View.initialize();
        _model = model;
        _fontHero = resolveFont(["RobotoCondensedBold", "BionicBold", "RobotoRegular"], 52, Graphics.FONT_NUMBER_HOT);
        _fontSplit = resolveFont(["RobotoCondensedBold", "RobotoRegular"], 38, Graphics.FONT_NUMBER_MILD);
        _fontLabel = resolveFont(["RobotoCondensedRegular", "RobotoRegular"], 20, Graphics.FONT_XTINY);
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
        _page = (page + 5) % 5;
    }

    function page() as Number {
        return _page;
    }

    function setArchiveWarning(show as Boolean) as Void {
        _archiveWarning = show;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        TriathlonIcons.drawPageDots(dc, _page, 5);

        if (_page == 0) {
            drawOverviewPage(dc);
        } else if (_page == 1) {
            drawSplitsPage(dc);
        } else if (_page == 2) {
            drawTrainingEffectPage(dc);
        } else if (_page == 3) {
            drawRouteMapPage(dc);
        } else {
            drawOverallPage(dc);
        }
        if (_archiveWarning) {
            dc.setColor(0x301010, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(0, dc.getHeight() - 30, dc.getWidth(), 30);
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(
                dc.getWidth() / 2,
                dc.getHeight() - 24,
                Graphics.FONT_XTINY,
                WatchUi.loadResource(Rez.Strings.ErrSummaryArchive) as String,
                Graphics.TEXT_JUSTIFY_CENTER
            );
        }
    }

    function drawOverviewPage(dc as Graphics.Dc) as Void {
        var cx = dc.getWidth() / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 52, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummaryOverview) as String, Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 73, _fontLabel, _model.summaryRaceLabel(), Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx, 96, _fontLabel,
            WatchUi.loadResource(Rez.Strings.LabelTotalTime) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 120, _fontHero, formatCompact(_model.totalTime()), Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(60, 190, dc.getWidth() - 60, 190);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - 72, 207, _fontLabel,
            WatchUi.loadResource(Rez.Strings.LabelDistance) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - 72, 234, _fontSplit,
            (_model.totalDistance() / 1000.0).format("%.2f"), Graphics.TEXT_JUSTIFY_CENTER);

        var hasCalories = _model.totalCalories() > 0;
        var rightTitleRes = hasCalories ? Rez.Strings.LabelCalories : Rez.Strings.LabelAvgHr;
        var rightVal = hasCalories ? _model.totalCalories().toString() :
            (_model.averageHeartRate() > 0 ? _model.averageHeartRate().toString() : "--");
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + 72, 207, _fontLabel,
            WatchUi.loadResource(rightTitleRes) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + 72, 234, _fontSplit, rightVal, Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 326, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummarySplits) as String, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawSplitsPage(dc as Graphics.Dc) as Void {
        var cx = dc.getWidth() / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 62, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummarySplits) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(75, 73, 120, 73);
        dc.drawLine(270, 73, 315, 73);

        var rows = _model.activeSportIndices();
        var y = rows.size() == 2 ? 140 : 114;
        var step = rows.size() == 2 ? 80 : 64;
        for (var i = 0; i < rows.size(); i += 1) {
            var idx = rows[i];
            var kind = _model.stageKind(idx);
            var st = _model.stage(idx);
            TriathlonIcons.drawStageIcon(dc, kind, 94, y + 22);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(132, y, _fontSplit, formatCompact(st[:time] as Number), Graphics.TEXT_JUSTIFY_LEFT);
            var sub = kind == _model.STAGE_BIKE ? ((st[:avgSpeed] as Float) * 3.6).format("%.1f") + " km/h" :
                (kind == _model.STAGE_SWIM ? formatSwimPace(st[:avgSpeed] as Float) : formatPace(st[:avgSpeed] as Float));
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(258, y + 12, Graphics.FONT_XTINY, sub, Graphics.TEXT_JUSTIFY_LEFT);
            y += step;
        }

        var t1 = formatCompact(_model.stage(1)[:time] as Number);
        var transText = "T1 " + t1;
        if (_model.stageCount() > 3) {
            var t2 = formatCompact(_model.stage(3)[:time] as Number);
            transText += "   •   T2 " + t2;
        }
        dc.setColor(TriathlonIcons.COLOR_TRANSITION, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 305, Graphics.FONT_XTINY, transText, Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 339, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummaryTrainingEffect) as String, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawRouteMapPage(dc as Graphics.Dc) as Void {
        var cx = dc.getWidth() / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 58, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummaryRouteMap) as String, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(0x303030, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(68, 76, 322, 76);

        var rows = _model.activeSportIndices();
        if (rows.size() == 2) {
            drawRouteCard(dc, rows[0], 112, 86);
            drawRouteCard(dc, rows[1], 218, 86);
        } else {
            drawRouteCard(dc, rows[0], 88, 64);
            drawRouteCard(dc, rows[1], 166, 64);
            drawRouteCard(dc, rows[2], 244, 64);
        }

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 337, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummaryOverall) as String, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawRouteCard(dc as Graphics.Dc, stageIndex as Number, y as Number, cardH as Number) as Void {
        var kind = _model.stageKind(stageIndex);
        var color = TriathlonIcons.stageColor(kind);
        var cardX = 55;
        var cardW = dc.getWidth() - (cardX * 2);
        dc.setColor(0x0B1117, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cardX, y, cardW, cardH, 12);
        dc.setPenWidth(2);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(cardX, y, cardW, cardH, 12);
        dc.setPenWidth(1);

        drawLegTrack(dc, _model.trackForStage(stageIndex), color, cardX + 10, y + 8, 178, cardH - 16);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var label = _model.stage(stageIndex)[:routeLabel] as String;
        dc.drawText(cardX + 234, y + (cardH / 2) - 10, Graphics.FONT_XTINY,
            label, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawLegTrack(
        dc as Graphics.Dc,
        track as Array<Array<Float>>,
        color as Number,
        x as Number,
        y as Number,
        width as Number,
        height as Number
    ) as Void {
        if (track.size() == 0) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + (width / 2), y + (height / 2) - 10, Graphics.FONT_XTINY,
                WatchUi.loadResource(Rez.Strings.RouteNoGps) as String, Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }

        var minLat = track[0][0];
        var maxLat = track[0][0];
        var minLon = track[0][1];
        var maxLon = track[0][1];
        for (var i = 1; i < track.size(); i += 1) {
            var point = track[i];
            if (point[0] < minLat) { minLat = point[0]; }
            if (point[0] > maxLat) { maxLat = point[0]; }
            if (point[1] < minLon) { minLon = point[1]; }
            if (point[1] > maxLon) { maxLon = point[1]; }
        }

        var latSpan = maxLat - minLat;
        var lonSpan = maxLon - minLon;
        if (latSpan < 0.000001) { latSpan = 0.000001; }
        if (lonSpan < 0.000001) { lonSpan = 0.000001; }

        var meanLatRadians = ((minLat + maxLat) / 2.0) * 0.0174532925;
        var lonScaleFactor = Math.cos(meanLatRadians);
        if (lonScaleFactor < 0.000001) { lonScaleFactor = 0.000001; }
        var projectedLonSpan = lonSpan * lonScaleFactor;
        var padding = 5;
        var innerW = width - (padding * 2);
        var innerH = height - (padding * 2);
        var scaleX = innerW.toFloat() / projectedLonSpan;
        var scaleY = innerH.toFloat() / latSpan;
        var scale = scaleX < scaleY ? scaleX : scaleY;
        var routeW = (projectedLonSpan * scale).toNumber();
        var routeH = (latSpan * scale).toNumber();
        var left = x + padding + ((innerW - routeW) / 2);
        var top = y + padding + ((innerH - routeH) / 2);

        dc.setPenWidth(3);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var previousX = 0;
        var previousY = 0;
        for (var i = 0; i < track.size(); i += 1) {
            var point = track[i];
            var px = left + (((point[1] - minLon) * lonScaleFactor * scale).toNumber());
            var py = top + (((maxLat - point[0]) * scale).toNumber());
            if (i > 0) {
                dc.drawLine(previousX, previousY, px, py);
            }
            previousX = px;
            previousY = py;
        }

        var first = track[0];
        var startX = left + (((first[1] - minLon) * lonScaleFactor * scale).toNumber());
        var startY = top + (((maxLat - first[0]) * scale).toNumber());
        dc.setPenWidth(1);
        dc.setColor(0x22D879, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(startX, startY, 4);

        var last = track[track.size() - 1];
        var finishX = left + (((last[1] - minLon) * lonScaleFactor * scale).toNumber());
        var finishY = top + (((maxLat - last[0]) * scale).toNumber());
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(finishX, finishY, 3);
    }

    function drawTrainingEffectPage(dc as Graphics.Dc) as Void {
        var cx = dc.getWidth() / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 38, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummaryTrainingEffect) as String, Graphics.TEXT_JUSTIFY_CENTER);

        var te = _model.trainingEffect();
        var teColor = TriathlonIcons.trainingEffectColor(te);
        var teLabel = TriathlonIcons.trainingEffectLabel(te);

        dc.setColor(teColor, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - 96, 76, 192, 42, 21);
        dc.setColor(0x111111, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - 92, 80, 184, 34, 17);
        dc.setColor(teColor, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(cx - 92, 80, 184, 34, 17);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var badgeTextY = 97 - (dc.getFontHeight(_fontLabel) / 2);
        dc.drawText(cx, badgeTextY, _fontLabel, teLabel, Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 126, _fontHero, te <= 0.0 ? "--" : te.format("%.1f"), Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 198, Graphics.FONT_XTINY,
            WatchUi.loadResource(Rez.Strings.LabelHrZones) as String, Graphics.TEXT_JUSTIFY_CENTER);

        var zones = _model.zoneSeconds();
        var totalZ = 0;
        for (var i = 0; i < 5; i += 1) {
            totalZ += zones[i];
        }
        var barW = 36;
        var gap = 10;
        var startX = cx - (((barW * 5) + (gap * 4)) / 2);
        var baseLineY = 296;
        var maxH = 66;
        for (var i = 0; i < 5; i += 1) {
            var x = startX + i * (barW + gap);
            var h = totalZ > 0 ? ((zones[i].toFloat() / totalZ.toFloat()) * maxH).toNumber() : 0;
            if (h < 4) {
                h = 4;
            }
            dc.setColor(0x222222, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, baseLineY - maxH, barW, maxH, 4);
            dc.setColor(
                zones[i] > 0 ? TriathlonIcons.zoneColor(i + 1) : 0x333333,
                Graphics.COLOR_TRANSPARENT
            );
            dc.fillRoundedRectangle(x, baseLineY - h, barW, h, 4);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + (barW / 2), baseLineY + 2, Graphics.FONT_XTINY,
                "Z" + (i + 1).toString(), Graphics.TEXT_JUSTIFY_CENTER);
        }

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 336, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummaryRouteMap) as String, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawOverallPage(dc as Graphics.Dc) as Void {
        var cx = dc.getWidth() / 2;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 52, _fontLabel,
            WatchUi.loadResource(Rez.Strings.SummaryOverall) as String, Graphics.TEXT_JUSTIFY_CENTER);

        var rows = [
            [WatchUi.loadResource(Rez.Strings.SummaryDistance) as String,
                (_model.totalDistance() / 1000.0).format("%.2f") + " km"],
            [WatchUi.loadResource(Rez.Strings.SummaryTime) as String,
                formatTime(_model.totalTime())],
            [WatchUi.loadResource(Rez.Strings.SummaryCalories) as String,
                _model.totalCalories().toString() + " Cal"],
            [WatchUi.loadResource(Rez.Strings.SummaryAvgHr) as String,
                (_model.averageHeartRate() > 0 ? _model.averageHeartRate().toString() : "--") + " bpm"],
            [WatchUi.loadResource(Rez.Strings.SummaryMaxHr) as String,
                (_model.maxHeartRate() > 0 ? _model.maxHeartRate().toString() : "--") + " bpm"],
            [WatchUi.loadResource(Rez.Strings.SummaryFuel) as String,
                "H2O " + _model.hydrationCount().toString() + " • GEL " + _model.gelCount().toString()]
        ];
        var y = 94;
        for (var i = 0; i < rows.size(); i += 1) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(64, y, Graphics.FONT_XTINY,
                (rows[i][0] as String) + ":", Graphics.TEXT_JUSTIFY_LEFT);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(dc.getWidth() - 64, y, Graphics.FONT_XTINY,
                rows[i][1] as String, Graphics.TEXT_JUSTIFY_RIGHT);
            if (i < rows.size() - 1) {
                dc.setColor(0x202020, Graphics.COLOR_TRANSPARENT);
                dc.drawLine(64, y + 27, dc.getWidth() - 64, y + 27);
            }
            y += 37;
        }
    }

    function formatTime(milliseconds as Number or Null) as String {
        if (milliseconds == null || milliseconds < 0) {
            return "00:00:00";
        }
        var seconds = (milliseconds / 1000).toNumber();
        var hours = (seconds / 3600).toNumber();
        var minutes = ((seconds % 3600) / 60).toNumber();
        var remainder = seconds % 60;
        return twoDigits(hours) + ":" + twoDigits(minutes) + ":" + twoDigits(remainder);
    }

    function formatCompact(milliseconds as Number or Null) as String {
        if (milliseconds == null || milliseconds < 0) {
            return "0:00";
        }
        var seconds = (milliseconds / 1000).toNumber();
        var hours = (seconds / 3600).toNumber();
        var minutes = ((seconds % 3600) / 60).toNumber();
        var remainder = seconds % 60;
        if (hours > 0) {
            return hours.toString() + ":" + twoDigits(minutes) + ":" + twoDigits(remainder);
        }
        return minutes.toString() + ":" + twoDigits(remainder);
    }

    function twoDigits(value as Number) as String {
        return value < 10 ? "0" + value.toString() : value.toString();
    }

    function formatPaceForMeters(speed as Float, meters as Float, suffix as String) as String {
        if (speed <= 0.0) {
            return "--:-- " + suffix;
        }
        var totalSeconds = (meters / speed).toNumber();
        var minutes = totalSeconds / 60;
        var remainder = totalSeconds % 60;
        return twoDigits(minutes) + ":" + twoDigits(remainder) + " " + suffix;
    }

    function formatPace(speed as Float) as String {
        return formatPaceForMeters(speed, 1000.0, "/km");
    }

    function formatSwimPace(speed as Float) as String {
        return formatPaceForMeters(speed, 100.0, "/100m");
    }
}

class ArchivedSummaryDelegate extends WatchUi.BehaviorDelegate {
    var _summaryView as SummaryView;
    var _model as TriathlonModel;

    function initialize(summaryView as SummaryView, model as TriathlonModel) {
        BehaviorDelegate.initialize();
        _summaryView = summaryView;
        _model = model;
    }

    function onSelect() as Boolean {
        _summaryView.setPage(_summaryView.page() + 1);
        WatchUi.requestUpdate();
        return true;
    }

    function onNextPage() as Boolean {
        _summaryView.setPage(_summaryView.page() + 1);
        WatchUi.requestUpdate();
        return true;
    }

    function onPreviousPage() as Boolean {
        _summaryView.setPage(_summaryView.page() - 1);
        WatchUi.requestUpdate();
        return true;
    }

    function onBack() as Boolean {
        _model.reset();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}
