import Toybox.Graphics;
import Toybox.Lang;
import Toybox.UserProfile;
import Toybox.WatchUi;

module TriathlonIcons {
    const COLOR_SWIM = 0x20C7F2;
    const COLOR_BIKE = 0x25D36F;
    const COLOR_RUN = 0xFF7048;
    const COLOR_TRANSITION = 0x914FE8;
    const COLOR_GARMIN_CYAN = 0x00A8E8;
    const COLOR_HYDRATE = 0x00B9FF;
    const COLOR_GEL = 0xFFAF00;

    var _cache as Dictionary = {};

    (:debug)
    function isDebugBuild() as Boolean {
        return true;
    }

    (:release)
    function isDebugBuild() as Boolean {
        return false;
    }

    function stageColor(stageKind as Number) as Number {
        if (stageKind == 0) {
            return COLOR_SWIM;
        }
        if (stageKind == 1 || stageKind == 3) {
            return COLOR_TRANSITION;
        }
        if (stageKind == 2) {
            return COLOR_BIKE;
        }
        if (stageKind == 4) {
            return COLOR_RUN;
        }
        return COLOR_GARMIN_CYAN;
    }

    function loadBitmap(resId as ResourceId) as WatchUi.BitmapResource {
        if (!_cache.hasKey(resId)) {
            _cache[resId] = WatchUi.loadResource(resId) as WatchUi.BitmapResource;
        }
        return _cache[resId] as WatchUi.BitmapResource;
    }

    function drawBitmapCentered(dc as Graphics.Dc, resId as ResourceId, cx as Number, cy as Number) as Void {
        var bmp = loadBitmap(resId);
        var x = cx - (bmp.getWidth() / 2);
        var y = cy - (bmp.getHeight() / 2);
        dc.drawBitmap(x, y, bmp);
    }

    function drawTriathlonLogo(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        drawBitmapCentered(dc, Rez.Drawables.TriLogo, cx, cy);
    }

    function drawStageIcon(dc as Graphics.Dc, stageKind as Number, cx as Number, cy as Number) as Void {
        if (stageKind == 0) {
            drawBitmapCentered(dc, Rez.Drawables.IconSwim, cx, cy);
        } else if (stageKind == 2) {
            drawBitmapCentered(dc, Rez.Drawables.IconBike, cx, cy);
        } else if (stageKind == 4) {
            drawBitmapCentered(dc, Rez.Drawables.IconRun, cx, cy);
        } else {
            drawTransitionIcon(dc, cx, cy);
        }
    }

    function drawTransitionSequence(
        dc as Graphics.Dc,
        fromKind as Number,
        toKind as Number,
        cx as Number,
        cy as Number
    ) as Void {
        if (fromKind == 0 && toKind == 2) {
            drawBitmapCentered(dc, Rez.Drawables.TransitionSwimBike, cx, cy);
        } else if (fromKind == 2 && toKind == 4) {
            drawBitmapCentered(dc, Rez.Drawables.TransitionBikeRun, cx, cy);
        } else {
            drawStageIcon(dc, fromKind, cx - 44, cy);
            dc.setColor(COLOR_TRANSITION, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(3);
            dc.drawLine(cx - 14, cy, cx + 10, cy);
            dc.fillPolygon([[cx + 16, cy], [cx + 6, cy - 6], [cx + 6, cy + 6]]);
            dc.setPenWidth(1);
            drawStageIcon(dc, toKind, cx + 44, cy);
        }
    }

    function drawTransitionIcon(dc as Graphics.Dc, cx as Number, cy as Number) as Void {
        dc.setColor(COLOR_TRANSITION, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        dc.drawLine(cx - 15, cy - 9, cx + 10, cy - 9);
        dc.drawLine(cx + 10, cy - 9, cx + 3, cy - 15);
        dc.drawLine(cx + 10, cy - 9, cx + 3, cy - 3);
        dc.fillPolygon([[cx + 14, cy - 9], [cx + 5, cy - 15], [cx + 5, cy - 3]]);
        dc.drawLine(cx + 15, cy + 9, cx - 10, cy + 9);
        dc.drawLine(cx - 10, cy + 9, cx - 3, cy + 3);
        dc.drawLine(cx - 10, cy + 9, cx - 3, cy + 15);
        dc.fillPolygon([[cx - 14, cy + 9], [cx - 5, cy + 3], [cx - 5, cy + 15]]);
        dc.setPenWidth(1);
    }

    function drawPageDots(dc as Graphics.Dc, activeIndex as Number, count as Number) as Void {
        var x = 22;
        var spacing = 14;
        var startY = (dc.getHeight() / 2) - (((count - 1) * spacing) / 2);
        for (var i = 0; i < count; i += 1) {
            var y = startY + (i * spacing);
            if (i == activeIndex) {
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x, y, 4);
            } else {
                dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(x, y, 3);
            }
        }
    }

    function drawHeart(dc as Graphics.Dc, cx as Number, cy as Number, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx - 5, cy - 3, 5);
        dc.fillCircle(cx + 5, cy - 3, 5);
        dc.fillPolygon([[cx - 10, cy], [cx + 10, cy], [cx, cy + 11]]);
    }

    function heartRateZone(hr as Number or Null) as Number {
        if (hr == null || hr <= 0) {
            return 0;
        }
        var zones = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_GENERIC);
        if (zones == null || zones.size() < 6) {
            return 0;
        }
        for (var i = 1; i <= 5; i += 1) {
            if (hr <= zones[i]) {
                return i;
            }
        }
        return 5;
    }

    function zoneColor(zone as Number) as Number {
        if (zone == 1) {
            return 0xAAAAAA;
        }
        if (zone == 2) {
            return 0x00AAFF;
        }
        if (zone == 3) {
            return 0x00DD55;
        }
        if (zone == 4) {
            return 0xFF9900;
        }
        if (zone == 5) {
            return 0xFF3322;
        }
        return Graphics.COLOR_WHITE;
    }

    function trainingEffectColor(te as Float) as Number {
        if (te >= 5.0) {
            return 0xFF2222;
        }
        if (te >= 4.0) {
            return 0xFF5511;
        }
        if (te >= 3.0) {
            return 0xFFAA00;
        }
        if (te >= 2.0) {
            return 0x00DD55;
        }
        if (te >= 1.0) {
            return 0x00AAFF;
        }
        return 0x666666;
    }

    function trainingEffectLabel(te as Float) as String {
        if (te >= 5.0) {
            return WatchUi.loadResource(Rez.Strings.TeOverreaching) as String;
        }
        if (te >= 4.0) {
            return WatchUi.loadResource(Rez.Strings.TeThreshold) as String;
        }
        if (te >= 3.0) {
            return WatchUi.loadResource(Rez.Strings.TeTempo) as String;
        }
        if (te >= 2.0) {
            return WatchUi.loadResource(Rez.Strings.TeBase) as String;
        }
        if (te >= 1.0) {
            return WatchUi.loadResource(Rez.Strings.TeMaintaining) as String;
        }
        return WatchUi.loadResource(Rez.Strings.TeRecovery) as String;
    }
}
