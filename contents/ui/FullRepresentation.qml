import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.process as Process
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.plasmoid

Item {
    // exact fit

    id: root

    // row height mirrors the delegate formula
    readonly property int rowH: Math.max(Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 4, root.measuredRowH)
    readonly property int headerH: Math.ceil(Kirigami.Units.gridUnit * 1.8)
    readonly property int marginsH: Kirigami.Units.largeSpacing * 3 // top + bottom + gap
    readonly property int maxPopupHeight: {
        var sH = (typeof Screen !== "undefined" && Screen.height > 0) ? Screen.height : 0;
        var aH = (typeof Screen !== "undefined" && Screen.desktopAvailableHeight > 0) ? Screen.desktopAvailableHeight : sH;
        if (sH <= 0)
            return 0;

        var hardMax = Math.floor(Math.min(aH, sH * 0.95) - Kirigami.Units.gridUnit * 2);
        return Math.max(marginsH + headerH + rowH * 4, hardMax);
    }
    readonly property bool showTopInfoBar: (root.uptimeDisplayMode === 1 && root.systemUptimeStr !== "") || root.cpuTempStr !== "" || root.gpuTempStr !== ""
    readonly property bool showBottomStatusBar: root.uptimeDisplayMode === 2 && root.systemUptimeStr !== ""
    // While the model is loading rows is empty; use a tall enough fallback
    // so Plasma never caches a 1-row height.  Once data arrives we snap to
    // the exact count.  Updating minimumHeight and maximumHeight in valid
    // min <= max order forces Plasma to respect dynamic counts without races.
    readonly property int popupHeight: {
        var rawH;
        if (rowsModel.count === 0) {
            rawH = Kirigami.Units.gridUnit * 20;
        } else {
            rawH = marginsH + headerH + rowsModel.count * rowH;
            if (root.showTopInfoBar) {
                var topH = Kirigami.Units.gridUnit * 1.5;
                if (typeof topInfoRow !== "undefined" && topInfoRow && topInfoRow.implicitHeight > 0)
                    topH = Math.max(topH, Math.ceil(topInfoRow.implicitHeight) + Kirigami.Units.largeSpacing);

                rawH += Math.ceil(topH);
            }
            if (root.showBottomStatusBar) {
                var botH = Kirigami.Units.gridUnit * 1.5;
                if (typeof bottomStatusBar !== "undefined" && bottomStatusBar && bottomStatusBar.implicitHeight > 0)
                    botH = Math.max(botH, Math.ceil(bottomStatusBar.implicitHeight) + Kirigami.Units.largeSpacing);

                rawH += Math.ceil(botH);
            }
        }
        return maxPopupHeight > 0 ? Math.min(rawH, maxPopupHeight) : rawH;
    }
    readonly property int colName: 0
    readonly property int colIcon: 1
    readonly property int colCpu: 2
    readonly property int colMem: 3
    property int cpuCoreCount: 16
    property bool coreCountLoaded: false
    readonly property int refreshMs: Math.max(1000, (Plasmoid.configuration.refreshInterval || 3) * 1000)
    // Adjust these widths to your preference
    property int nameWidth: 300
    property int cpuWidth: 80
    property int memWidth: 100 // back to normal (no debug)
    readonly property bool isWindowVisible: root.Window.window ? root.Window.window.visible : false
    property string sortColumn: "cpu"
    property bool sortAscending: false
    property var rowPidsById: ({})
    property var vmRows: []
    property var browserProfileRows: []
    property var cachedDesktopIcons: ({})
    property var cachedDesktopApps: ({})
    property var standaloneProcs: ({})
    property var prevCpuTicks: ({})
    property var prevVmTicks: ({})
    property var pssCache: ({})
    property var wrapperOnlyPids: ({})
    property bool wrapperPidsLoaded: false
    property real lastCpuPollTime: 0
    property real lastVmPollTime: 0
    property real lastPssPollTime: 0
    property bool desktopIconsLoaded: false
    property bool firstUpdatePending: false
    property int heightReconcileAttempts: 0
    property int measuredRowH: 0
    readonly property string rowMetricSignature: Kirigami.Theme.defaultFont.family + "|" + Kirigami.Theme.defaultFont.pointSize + "|" + Kirigami.Theme.defaultFont.pixelSize + "|" + Kirigami.Units.iconSizes.small
    property string systemUptimeStr: ""
    property string cpuTempStr: ""
    property string gpuTempStr: ""
    property real cpuTempVal: NaN
    property real gpuTempVal: NaN
    property bool hwmonChecked: false
    property bool hwmonCpuFound: false
    property bool hwmonGpuFound: false
    readonly property int uptimeDisplayMode: {
        var val = Plasmoid.configuration.systemUptimeDisplay;
        return (val === undefined) ? 2 : val;
    }
    readonly property bool useCustomInfoColor: Boolean(Plasmoid.configuration.useCustomInfoColor)
    readonly property color uptimeDataColor: {
        var custom = String(Plasmoid.configuration.uptimeValueColor || "").trim();
        return (useCustomInfoColor && custom.length > 0) ? custom : Kirigami.Theme.highlightColor;
    }
    readonly property bool tempColorByThreshold: {
        var val = Plasmoid.configuration.tempColorByThreshold;
        return (val === undefined) ? true : Boolean(val);
    }
    readonly property int tempWarmThreshold: {
        var val = Number(Plasmoid.configuration.tempWarmThreshold);
        return (!isNaN(val) && val > 0) ? Math.round(val) : 65;
    }
    readonly property int tempHotThreshold: {
        var val = Number(Plasmoid.configuration.tempHotThreshold);
        var hot = (!isNaN(val) && val > 0) ? Math.round(val) : 80;
        return Math.max(tempWarmThreshold + 1, hot);
    }
    readonly property bool useCustomTempColors: Boolean(Plasmoid.configuration.useCustomTempColors)
    readonly property color customCoolColor: {
        var c = String(Plasmoid.configuration.tempCoolColor || "").trim();
        return c.length > 0 ? c : "#27ae60";
    }
    readonly property color customWarmColor: {
        var c = String(Plasmoid.configuration.tempWarmColor || "").trim();
        return c.length > 0 ? c : "#f67400";
    }
    readonly property color customHotColor: {
        var c = String(Plasmoid.configuration.tempHotColor || "").trim();
        return c.length > 0 ? c : "#da4453";
    }

    function tempColorForValue(tempC) {
        if (!root.tempColorByThreshold || isNaN(tempC))
            return root.uptimeDataColor;

        if (tempC >= root.tempHotThreshold)
            return root.useCustomTempColors ? root.customHotColor : Kirigami.Theme.negativeTextColor;

        if (tempC >= root.tempWarmThreshold)
            return root.useCustomTempColors ? root.customWarmColor : Kirigami.Theme.neutralTextColor;

        return root.useCustomTempColors ? root.customCoolColor : Kirigami.Theme.positiveTextColor;
    }

    function resolveBrowserIcon(appTitle, wmClass, profName, fallbackIcon) {
        var desktopIcons = root.cachedDesktopIcons;
        var lookupKey = wmClass ? wmClass.toLowerCase() : (profName ? profName.toLowerCase() : "");
        if (lookupKey && desktopIcons[lookupKey])
            return desktopIcons[lookupKey];
        if (wmClass && desktopIcons["zen-" + lookupKey])
            return desktopIcons["zen-" + lookupKey];
        if (appTitle && desktopIcons[appTitle.toLowerCase()])
            return desktopIcons[appTitle.toLowerCase()];
        return fallbackIcon;
    }

    function parseMemoryBytes(str) {
        if (!str)
            return 0;

        var s = String(str).trim();
        var match = s.match(/^([\d.]+)\s*([A-Za-z]+)?/);
        if (!match)
            return 0;

        var num = parseFloat(match[1]);
        if (isNaN(num))
            return 0;

        var unit = (match[2] || "b").toLowerCase();
        var multiplier = 1;
        if (unit.indexOf("t") >= 0)
            multiplier = 1024 * 1024 * 1024 * 1024;
        else if (unit.indexOf("g") >= 0)
            multiplier = 1024 * 1024 * 1024;
        else if (unit.indexOf("m") >= 0)
            multiplier = 1024 * 1024;
        else if (unit.indexOf("k") >= 0)
            multiplier = 1024;
        return num * multiplier;
    }

    function formatMemoryBytes(bytes) {
        if (!bytes || bytes <= 0)
            return "0 MiB";

        var gb = bytes / (1024 * 1024 * 1024);
        if (gb >= 1)
            return gb.toFixed(1) + " GiB";

        var mb = bytes / (1024 * 1024);
        if (mb >= 1)
            return mb.toFixed(1) + " MiB";

        return (bytes / 1024).toFixed(0) + " KiB";
    }

    function parseLeadingNumber(str) {
        if (!str)
            return 0;

        var cleaned = String(str).replace(/[^0-9.-]/g, '');
        return parseFloat(cleaned) || 0;
    }

    function formatUptime(seconds) {
        var s = Math.floor(seconds);
        if (s < 60)
            return s + "s";

        var m = Math.floor(s / 60);
        s = s % 60;
        if (m < 60)
            return m + "m " + s + "s";

        var h = Math.floor(m / 60);
        m = m % 60;
        if (h < 24)
            return h + "h " + m + "m";

        var d = Math.floor(h / 24);
        h = h % 24;
        return d + "d " + h + "h";
    }

    function rebuildRows() {
        if (!root.isWindowVisible)
            return;

        if (root.uptimeDisplayMode === 0)
            root.systemUptimeStr = "";

        var out = [];
        var handledBrowserTitles = {
        };
        if (root.browserProfileRows && root.browserProfileRows.length > 0) {
            for (var b = 0; b < root.browserProfileRows.length; b++) {
                var bRow = root.browserProfileRows[b];
                var resolvedIcon = root.resolveBrowserIcon(bRow.appTitle, bRow.wmClass, bRow.profName, bRow.defaultIcon || bRow.iconName);
                out.push({
                    "rowId": bRow.rowId,
                    "appName": bRow.appName,
                    "iconName": resolvedIcon,
                    "cpuFmt": bRow.cpuFmt,
                    "cpuRaw": bRow.cpuRaw,
                    "memFmt": bRow.memFmt,
                    "memVal": bRow.memVal,
                    "pids": bRow.pids
                });
                if (bRow.appTitle) {
                    var tLower = bRow.appTitle.toLowerCase();
                    handledBrowserTitles[tLower] = true;
                    if (tLower === "zen")
                        handledBrowserTitles["zen"] = true;

                    if (tLower.indexOf("firefox") !== -1)
                        handledBrowserTitles["firefox"] = true;

                    if (tLower.indexOf("chrome") !== -1)
                        handledBrowserTitles["chrome"] = true;

                    if (tLower.indexOf("brave") !== -1)
                        handledBrowserTitles["brave"] = true;

                }
            }
        }
        var n = appModel.rowCount();
        for (var i = 0; i < n; i++) {
            var nameIdx = appModel.index(i, root.colName);
            var iconIdx = appModel.index(i, root.colIcon);
            var cpuIdx = appModel.index(i, root.colCpu);
            var memIdx = appModel.index(i, root.colMem);
            var appName = String(appModel.data(nameIdx, Process.ProcessDataModel.Value) || "");
            var appLower = appName.toLowerCase();
            if ((handledBrowserTitles["zen"] && /\bzen\b/.test(appLower)) ||
                (handledBrowserTitles["firefox"] && /\bfirefox\b/.test(appLower)) ||
                (handledBrowserTitles["chrome"] && (/\b(google-)?chrome\b/.test(appLower) || /\bchromium\b/.test(appLower))) ||
                (handledBrowserTitles["brave"] && /\bbrave\b/.test(appLower)))
                continue;

            if (appLower.indexOf("xdg-permission-store") !== -1 || appLower.indexOf("session.slice") !== -1)
                continue;

            var iconName = String(appModel.data(iconIdx, Process.ProcessDataModel.Value) || "application-x-executable");
            var cpuRaw = String(appModel.data(cpuIdx, Process.ProcessDataModel.FormattedValue) || "0.0 %");
            var memFmt = String(appModel.data(memIdx, Process.ProcessDataModel.FormattedValue) || "–");
            var pids = appModel.data(nameIdx, Process.ProcessDataModel.PIDs) || [];
            if (!pids || pids.length === 0)
                continue;

            if (root.wrapperPidsLoaded) {
                var hasLiveAppProc = false;
                for (var p = 0; p < pids.length; p++) {
                    var pidKey = String(parseInt(pids[p], 10));
                    if (!root.wrapperOnlyPids[pidKey]) {
                        hasLiveAppProc = true;
                        break;
                    }
                }
                if (!hasLiveAppProc)
                    continue;
            }
            var rawVal = root.parseLeadingNumber(cpuRaw);
            var scaledVal = rawVal / root.cpuCoreCount;
            if (isNaN(scaledVal) || !isFinite(scaledVal))
                scaledVal = 0;

            var splitGroups = {};
            var hasSplits = false;
            var remainingPids = [];
            var splitCpuTotal = 0;
            var splitMemTotal = 0;
            if (root.desktopIconsLoaded && root.standaloneProcs) {
                for (var spIdx = 0; spIdx < pids.length; spIdx++) {
                    var pidNum = parseInt(pids[spIdx], 10);
                    var sp = root.standaloneProcs[pidNum];
                    var deskApp = sp ? root.cachedDesktopApps[sp.base] : null;
                    if (deskApp && deskApp.name) {
                        var deskLower = deskApp.name.toLowerCase();
                        var sameApp = (deskLower === appLower ||
                                       appLower.indexOf(deskLower) !== -1 ||
                                       deskLower.indexOf(appLower) !== -1);
                        if (!sameApp) {
                            hasSplits = true;
                            if (!splitGroups[deskApp.name]) {
                                splitGroups[deskApp.name] = {
                                    "appName": deskApp.name,
                                    "iconName": deskApp.icon || "application-x-executable",
                                    "cpuRaw": 0,
                                    "memVal": 0,
                                    "pids": []
                                };
                            }
                            splitGroups[deskApp.name].cpuRaw += sp.cpuRaw;
                            splitGroups[deskApp.name].memVal += sp.memVal;
                            splitGroups[deskApp.name].pids.push(pidNum);
                            splitCpuTotal += sp.cpuRaw;
                            splitMemTotal += sp.memVal;
                            continue;
                        }
                    }
                    remainingPids.push(pids[spIdx]);
                }
            }

            if (hasSplits) {
                var remainingHasLive = false;
                for (var rp = 0; rp < remainingPids.length; rp++) {
                    var rKey = String(parseInt(remainingPids[rp], 10));
                    if (!root.wrapperPidsLoaded || !root.wrapperOnlyPids[rKey]) {
                        remainingHasLive = true;
                        break;
                    }
                }
                if (remainingHasLive) {
                    var adjCpu = Math.max(0, scaledVal - splitCpuTotal);
                    var adjMemVal = Math.max(0, root.parseMemoryBytes(memFmt) - splitMemTotal);
                    out.push({
                        "rowId": "app:" + appLower,
                        "appName": appName,
                        "iconName": iconName,
                        "cpuFmt": adjCpu.toFixed(1) + "%",
                        "cpuRaw": adjCpu,
                        "memFmt": root.formatMemoryBytes(adjMemVal),
                        "memVal": adjMemVal,
                        "pids": remainingPids
                    });
                }
                var sgKeys = Object.keys(splitGroups);
                for (var sg = 0; sg < sgKeys.length; sg++) {
                    var grp = splitGroups[sgKeys[sg]];
                    out.push({
                        "rowId": "app:" + grp.appName.toLowerCase(),
                        "appName": grp.appName,
                        "iconName": grp.iconName,
                        "cpuFmt": grp.cpuRaw.toFixed(1) + "%",
                        "cpuRaw": grp.cpuRaw,
                        "memFmt": root.formatMemoryBytes(grp.memVal),
                        "memVal": grp.memVal,
                        "pids": grp.pids
                    });
                }
            } else {
                out.push({
                    "rowId": "app:" + appLower,
                    "appName": appName,
                    "iconName": iconName,
                    "cpuFmt": scaledVal.toFixed(1) + "%",
                    "cpuRaw": scaledVal,
                    "memFmt": memFmt,
                    "memVal": root.parseMemoryBytes(memFmt),
                    "pids": pids
                });
            }
        }
        for (var j = 0; j < root.vmRows.length; j++) {
            out.push(root.vmRows[j]);
        }
        out.sort(function(a, b) {
            var res = 0;
            if (root.sortColumn === "name")
                res = a.appName.localeCompare(b.appName);
            else if (root.sortColumn === "cpu")
                res = a.cpuRaw - b.cpuRaw;
            else if (root.sortColumn === "mem")
                res = a.memVal - b.memVal;
            return root.sortAscending ? res : -res;
        });

        var seenIds = {};
        var nextPidsById = {};
        var targetIds = {};
        for (var u = 0; u < out.length; u++) {
            var baseId = out[u].rowId || ("app:" + (out[u].appName || "").toLowerCase());
            var count = seenIds[baseId] || 0;
            seenIds[baseId] = count + 1;
            var uniqueId = count === 0 ? baseId : (baseId + "#" + count);
            out[u].rowId = uniqueId;
            targetIds[uniqueId] = true;
            nextPidsById[uniqueId] = out[u].pids || [];
        }
        root.rowPidsById = nextPidsById;

        for (var r = rowsModel.count - 1; r >= 0; r--) {
            if (!targetIds[rowsModel.get(r).rowId])
                rowsModel.remove(r);
        }
        for (var idx = 0; idx < out.length; idx++) {
            var item = out[idx];
            var foundIdx = -1;
            for (var s = idx; s < rowsModel.count; s++) {
                if (rowsModel.get(s).rowId === item.rowId) {
                    foundIdx = s;
                    break;
                }
            }
            var pidCount = item.pids ? item.pids.length : 0;
            if (foundIdx === -1) {
                rowsModel.insert(idx, {
                    "rowId": item.rowId,
                    "appName": item.appName,
                    "iconName": item.iconName,
                    "cpuFmt": item.cpuFmt,
                    "cpuRaw": item.cpuRaw,
                    "memFmt": item.memFmt,
                    "memVal": item.memVal,
                    "pidCount": pidCount
                });
            } else {
                if (foundIdx !== idx)
                    rowsModel.move(foundIdx, idx, 1);

                var cur = rowsModel.get(idx);
                if (cur.appName !== item.appName)
                    rowsModel.setProperty(idx, "appName", item.appName);
                if (cur.iconName !== item.iconName)
                    rowsModel.setProperty(idx, "iconName", item.iconName);
                if (cur.cpuFmt !== item.cpuFmt)
                    rowsModel.setProperty(idx, "cpuFmt", item.cpuFmt);
                if (cur.cpuRaw !== item.cpuRaw)
                    rowsModel.setProperty(idx, "cpuRaw", item.cpuRaw);
                if (cur.memFmt !== item.memFmt)
                    rowsModel.setProperty(idx, "memFmt", item.memFmt);
                if (cur.memVal !== item.memVal)
                    rowsModel.setProperty(idx, "memVal", item.memVal);
                if (cur.pidCount !== pidCount)
                    rowsModel.setProperty(idx, "pidCount", pidCount);
            }
        }
    }

    function parseVMs(stdout) {
        if (!root.isWindowVisible)
            return;

        var raw = (stdout || "").trim();
        if (!raw) {
            root.vmRows = [];
            root.prevVmTicks = ({});
            root.lastVmPollTime = Date.now();
            root.rebuildRows();
            return;
        }
        var payload = null;
        try {
            payload = JSON.parse(raw);
        } catch (e) {
            return;
        }
        if (!payload || !Array.isArray(payload.vms))
            return;

        var now = Date.now();
        var dt = root.lastVmPollTime > 0 ? Math.max(0.1, (now - root.lastVmPollTime) / 1000) : 0;
        var clkTck = (payload.clkTck && payload.clkTck > 0) ? payload.clkTck : 100;
        var nextVmTicks = {};
        var temp = [];
        for (var i = 0; i < payload.vms.length; i++) {
            var vm = payload.vms[i];
            var pid = parseInt(vm.pid, 10);
            var ticks = Number(vm.ticks) || 0;
            var rssKb = Number(vm.rssKb) || 0;
            var vmName = String(vm.name || "QEMU VM");
            nextVmTicks[pid] = ticks;
            var scaledCpu = 0;
            if (dt > 0 && root.prevVmTicks && root.prevVmTicks[pid] !== undefined) {
                var tickDelta = Math.max(0, ticks - root.prevVmTicks[pid]);
                var cpuInst = (tickDelta / clkTck) / dt * 100;
                scaledCpu = cpuInst / root.cpuCoreCount;
                if (isNaN(scaledCpu) || !isFinite(scaledCpu))
                    scaledCpu = 0;
            }
            var memVal = rssKb * 1024;
            temp.push({
                "rowId": "vm:" + vmName.toLowerCase(),
                "appName": vmName + " (VM)",
                "iconName": "virt-manager",
                "cpuFmt": scaledCpu.toFixed(1) + "%",
                "cpuRaw": scaledCpu,
                "memFmt": root.formatMemoryBytes(memVal),
                "memVal": memVal,
                "pids": [pid]
            });
        }
        root.prevVmTicks = nextVmTicks;
        root.lastVmPollTime = now;
        root.vmRows = temp;
        root.rebuildRows();
    }

    function parseBrowserProfiles(stdout) {
        if (!root.isWindowVisible)
            return;

        var raw = (stdout || "").trim();
        if (!raw) {
            root.browserProfileRows = [];
            root.standaloneProcs = ({});
            root.rebuildRows();
            return;
        }
        var payload = null;
        try {
            payload = JSON.parse(raw);
        } catch (e) {
            return;
        }
        if (!payload || typeof payload !== "object")
            return;

        var now = Date.now();
        var dt = root.lastCpuPollTime > 0 ? Math.max(0.1, (now - root.lastCpuPollTime) / 1000) : 0;
        var clkTck = (payload.clkTck && payload.clkTck > 0) ? payload.clkTck : 100;
        var needPss = Boolean(payload.needPss);
        var nextCpuTicks = {};
        var nextStandaloneProcs = {};
        var nextPssCache = {};
        var nextWrappers = {};

        var wrapList = Array.isArray(payload.wrappers) ? payload.wrappers : [];
        for (var w = 0; w < wrapList.length; w++) {
            if (wrapList[w])
                nextWrappers[String(wrapList[w])] = true;
        }
        root.wrapperOnlyPids = nextWrappers;
        root.wrapperPidsLoaded = true;

        function resolveMemKb(pid, startT, rssKb, pssKb) {
            if (pssKb >= 0) {
                nextPssCache[pid] = { "pss": pssKb, "start": startT };
                return pssKb;
            }
            var cached = root.pssCache ? root.pssCache[pid] : null;
            if (cached && cached.start === startT) {
                nextPssCache[pid] = cached;
                return cached.pss;
            }
            return rssKb;
        }

        var appList = Array.isArray(payload.apps) ? payload.apps : [];
        for (var a = 0; a < appList.length; a++) {
            var ap = appList[a];
            if (!Array.isArray(ap) || ap.length < 7)
                continue;

            var apPid = parseInt(ap[0], 10);
            var apPpid = parseInt(ap[1], 10);
            var apTimes = Number(ap[2]) || 0;
            var apStart = String(ap[3]);
            var apRssKb = Number(ap[4]) || 0;
            var apPssKb = Number(ap[5]);
            var apBase = String(ap[6]).toLowerCase();
            var apMemKb = resolveMemKb(apPid, apStart, apRssKb, apPssKb);
            var apScaledCpu = 0;
            if (dt > 0 && root.prevCpuTicks && root.prevCpuTicks[apPid] !== undefined) {
                var apDelta = Math.max(0, apTimes - root.prevCpuTicks[apPid]);
                var apCpuInst = (apDelta / clkTck) / dt * 100;
                apScaledCpu = apCpuInst / root.cpuCoreCount;
                if (isNaN(apScaledCpu) || !isFinite(apScaledCpu))
                    apScaledCpu = 0;
            }
            nextCpuTicks[apPid] = apTimes;
            nextStandaloneProcs[apPid] = {
                "pid": apPid,
                "ppid": apPpid,
                "base": apBase,
                "cpuRaw": apScaledCpu,
                "memVal": apMemKb * 1024
            };
        }

        var profiles = {};
        var pidToProfKey = {};
        var children = [];
        var browserList = Array.isArray(payload.browsers) ? payload.browsers : [];
        for (var i = 0; i < browserList.length; i++) {
            var bp = browserList[i];
            if (!Array.isArray(bp) || bp.length < 12)
                continue;

            var pid = parseInt(bp[0], 10);
            var ppid = parseInt(bp[1], 10);
            var times = Number(bp[2]) || 0;
            var startT = String(bp[3]);
            var rssKb = Number(bp[4]) || 0;
            var pssKb = Number(bp[5]);
            var exe = String(bp[6] || "").toLowerCase();
            var isChild = Boolean(bp[7]);
            var parentArg = parseInt(bp[8], 10) || 0;
            var nameArg = String(bp[9] || "");
            var pArg = String(bp[10] || "");
            var profArg = String(bp[11] || "");

            var memKb = resolveMemKb(pid, startT, rssKb, pssKb);
            var cpuInst = 0;
            if (dt > 0 && root.prevCpuTicks && root.prevCpuTicks[pid] !== undefined) {
                var tickDelta = Math.max(0, times - root.prevCpuTicks[pid]);
                cpuInst = (tickDelta / clkTck) / dt * 100;
            }
            nextCpuTicks[pid] = times;

            if (!isChild) {
                var profName = "Default";
                var wmClass = "";
                if (nameArg) {
                    profName = nameArg;
                    wmClass = nameArg;
                } else if (pArg) {
                    profName = pArg;
                } else if (profArg) {
                    var pPath = profArg.replace(/\/+$/, "");
                    var lastSlash = pPath.lastIndexOf("/");
                    profName = lastSlash >= 0 ? pPath.substring(lastSlash + 1) : pPath;
                }
                var appTitle = "Zen";
                var defaultIcon = "zen-browser";
                var exeBase = exe.substring(exe.lastIndexOf("/") + 1);
                if (exeBase.indexOf("firefox") !== -1) {
                    appTitle = "Firefox";
                    defaultIcon = "firefox";
                } else if (exeBase.indexOf("chrome") !== -1 || exeBase.indexOf("chromium") !== -1) {
                    appTitle = "Chrome";
                    defaultIcon = "google-chrome";
                } else if (exeBase.indexOf("brave") !== -1) {
                    appTitle = "Brave";
                    defaultIcon = "brave-browser";
                }
                var iconName = root.resolveBrowserIcon(appTitle, wmClass, profName, defaultIcon);
                var profKey = (appTitle + ":" + profName).toLowerCase();
                if (!profiles[profKey]) {
                    profiles[profKey] = {
                        "rowId": "browser:" + profKey,
                        "appName": appTitle + " (" + profName + ")",
                        "iconName": iconName,
                        "defaultIcon": defaultIcon,
                        "wmClass": wmClass,
                        "profName": profName,
                        "cpuRaw": 0,
                        "memKb": 0,
                        "pids": [],
                        "appTitle": appTitle
                    };
                }
                profiles[profKey].cpuRaw += cpuInst;
                profiles[profKey].memKb += memKb;
                profiles[profKey].pids.push(pid);
                pidToProfKey[pid] = profKey;
            } else {
                children.push({
                    "pid": pid,
                    "ppid": ppid,
                    "parentArg": parentArg > 0 ? parentArg : null,
                    "cpu": cpuInst,
                    "memKb": memKb
                });
            }
        }
        root.prevCpuTicks = nextCpuTicks;
        root.lastCpuPollTime = now;
        root.pssCache = nextPssCache;
        if (needPss)
            root.lastPssPollTime = now;

        for (var j = 0; j < children.length; j++) {
            var c = children[j];
            var matchedKey = (c.parentArg && pidToProfKey[c.parentArg]) ? pidToProfKey[c.parentArg] : (pidToProfKey[c.ppid] ? pidToProfKey[c.ppid] : null);
            if (matchedKey && profiles[matchedKey]) {
                profiles[matchedKey].cpuRaw += c.cpu;
                profiles[matchedKey].memKb += c.memKb;
                profiles[matchedKey].pids.push(c.pid);
            }
        }
        var temp = [];
        var keys = Object.keys(profiles);
        for (var k = 0; k < keys.length; k++) {
            var pObj = profiles[keys[k]];
            var scaledCpu = pObj.cpuRaw / root.cpuCoreCount;
            if (isNaN(scaledCpu) || !isFinite(scaledCpu))
                scaledCpu = 0;

            var memVal = pObj.memKb * 1024;
            temp.push({
                "rowId": pObj.rowId,
                "appName": pObj.appName,
                "iconName": pObj.iconName,
                "defaultIcon": pObj.defaultIcon,
                "wmClass": pObj.wmClass,
                "profName": pObj.profName,
                "cpuFmt": scaledCpu.toFixed(1) + "%",
                "cpuRaw": scaledCpu,
                "memFmt": root.formatMemoryBytes(memVal),
                "memVal": memVal,
                "pids": pObj.pids,
                "isBrowserProfile": true,
                "appTitle": pObj.appTitle
            });
        }
        root.standaloneProcs = nextStandaloneProcs;
        root.browserProfileRows = temp;
        root.rebuildRows();
    }

    function syncPopupHeight() {
        var h = root.popupHeight;
        if (h <= 0)
            return;

        root.heightReconcileAttempts = 0;
        root.Layout.preferredHeight = h;
        // Maintain min <= max ordering so AppletPopup never clamps back to the
        // previous size while individual Layout bindings propagate.
        if (h > root.Layout.maximumHeight) {
            root.Layout.maximumHeight = h;
            root.Layout.minimumHeight = h;
        } else {
            root.Layout.minimumHeight = h;
            root.Layout.maximumHeight = h;
        }
        if (root.isWindowVisible && Math.abs(root.height - h) > 2)
            heightReconcileTimer.restart();
    }

    implicitWidth: Kirigami.Units.gridUnit * 32
    implicitHeight: popupHeight
    Layout.preferredWidth: implicitWidth
    Layout.minimumWidth: Kirigami.Units.gridUnit * 24
    onPopupHeightChanged: syncPopupHeight()
    onHeightChanged: {
        if (root.isWindowVisible && popupHeight > 0 && Math.abs(height - popupHeight) > 2)
            heightReconcileTimer.restart();
    }
    function triggerRefresh(skipBrowserProfiles) {
        if (!root.isWindowVisible)
            return;

        systemInfoSource.fetch();
        vmSource.fetchVMs();
        if (!skipBrowserProfiles)
            browserProfileSource.fetchBrowserProfiles();
        root.rebuildRows();
    }

    onRowMetricSignatureChanged: root.measuredRowH = 0
    onUptimeDisplayModeChanged: {
        if (uptimeDisplayMode === 0)
            root.systemUptimeStr = "";
        else if (root.isWindowVisible)
            systemInfoSource.fetch();
    }
    onIsWindowVisibleChanged: {
        if (isWindowVisible) {
            root.heightReconcileAttempts = 0;
            root.measuredRowH = 0;
            syncPopupHeight();
            heightReconcileTimer.restart();
            firstUpdatePending = true;
            if (!desktopIconsLoaded) {
                desktopIconSource.fetchIcons();
                triggerRefresh(true);
            } else {
                triggerRefresh(false);
            }
        } else {
            heightReconcileTimer.stop();
            firstUpdatePending = false;
            structuralTimer.stop();
            dataUpdateTimer.stop();
            systemInfoSource.disconnectActive();
            vmSource.disconnectActive();
            desktopIconSource.disconnectActive();
            browserProfileSource.disconnectActive();
            prevCpuTicks = ({});
            prevVmTicks = ({});
            pssCache = ({});
            wrapperOnlyPids = ({});
            wrapperPidsLoaded = false;
            lastCpuPollTime = 0;
            lastVmPollTime = 0;
            lastPssPollTime = 0;
        }
    }
    Component.onCompleted: {
        syncPopupHeight();
        if (isWindowVisible) {
            firstUpdatePending = true;
            if (!desktopIconsLoaded) {
                desktopIconSource.fetchIcons();
                triggerRefresh(true);
            } else {
                triggerRefresh(false);
            }
        }
    }
    onSortColumnChanged: rebuildRows()
    onSortAscendingChanged: rebuildRows()

    ListModel {
        id: rowsModel
    }

    Timer {
        id: heightReconcileTimer

        interval: 40
        running: false
        repeat: false
        onTriggered: {
            if (!root.isWindowVisible)
                return;

            var h = root.popupHeight;
            if (h <= 0 || Math.abs(root.height - h) <= 2) {
                root.heightReconcileAttempts = 0;
                return;
            }
            if (root.heightReconcileAttempts >= 5)
                return;

            root.heightReconcileAttempts++;
            var w = root.Window.window;
            if (w && w.visible) {
                if (root.height > h) {
                    root.Layout.maximumHeight = h + 1;
                    root.Layout.maximumHeight = h;
                } else {
                    root.Layout.minimumHeight = Math.max(1, h - 1);
                    root.Layout.minimumHeight = h;
                }
                if (root.height > 0) {
                    var pad = w.height - root.height;
                    if (pad >= 0 && pad < 100)
                        w.height = h + pad;
                }
            }
        }
    }

    Timer {
        id: structuralTimer

        interval: 25
        running: false
        repeat: false
        onTriggered: {
            if (root.isWindowVisible)
                root.rebuildRows();
        }
    }

    Timer {
        id: dataUpdateTimer

        interval: 250
        running: false
        repeat: false
        onTriggered: {
            if (root.isWindowVisible)
                root.rebuildRows();
        }
    }

    Process.ApplicationDataModel {
        id: appModel

        enabledAttributes: ["appName", "iconName", "usage", "memory"]
        enabled: root.isWindowVisible
        cgroupMapping: {
            "session.slice": "services",
            "background.slice": "services",
            "org.a11y.atspi.Registry": "services",
            "org.kde.discover.notifier": "services",
            "geoclue": "services",
            "org.kde.kunifiedpush": "services",
            "dconf.service": "services",
            "flatpak-session-helper.service": "services",
            "gpg-agent.service": "services",
            "org.kde.xwaylandvideobridge": "services",
            "org.kde.kalendarac": "services",
            "xdg-desktop-portal-gtk.service": "services",
            "org.kde.kdeconnect": "services",
            "org.kde.kwalletd6": "services",
            "org.kde.kclockd": "services",
            "session.slice/xdg-permission-store.service": "services",
            "xdg-permission-store.service": "services"
        }
        applicationOverrides: {
            "services": {
                "appName": i18nc("@label", "Background Services"),
                "iconName": "preferences-system-services"
            }
        }
        Component.onCompleted: {
            if (root.isWindowVisible)
                root.rebuildRows();
        }
        onModelReset: {
            if (root.isWindowVisible)
                structuralTimer.restart();
        }
        onRowsInserted: {
            if (root.isWindowVisible)
                structuralTimer.restart();
        }
        onRowsRemoved: {
            if (root.isWindowVisible)
                structuralTimer.restart();
        }
        onDataChanged: {
            if (!root.isWindowVisible)
                return;

            if (root.firstUpdatePending) {
                root.firstUpdatePending = false;
                structuralTimer.restart();
            } else if (!dataUpdateTimer.running) {
                dataUpdateTimer.start();
            }
        }
    }

    Timer {
        interval: root.refreshMs
        running: root.isWindowVisible
        repeat: true
        triggeredOnStart: false
        onTriggered: root.triggerRefresh()
    }

    Process.ProcessController {
        id: processController

        window: root.Window.window
    }

    Sensors.Sensor {
        sensorId: "cpu/all/coreCount"
        enabled: root.isWindowVisible && !root.coreCountLoaded
        onValueChanged: {
            if (value !== undefined && Number(value) > 0) {
                root.cpuCoreCount = Math.round(Number(value));
                root.coreCountLoaded = true;
            }
        }
    }

    // Fallback sensors only if /sys/class/hwmon lacks a matching CPU/GPU thermal device (e.g. proprietary NVIDIA)
    Sensors.Sensor {
        sensorId: "cpu/all/averageTemperature"
        updateRateLimit: root.cpuTempStr !== "" ? root.refreshMs : 0
        enabled: root.isWindowVisible && root.hwmonChecked && !root.hwmonCpuFound
        onValueChanged: {
            if (value !== undefined && !isNaN(value) && Number(value) > 0) {
                var c = Math.round(Number(value));
                root.cpuTempVal = c;
                root.cpuTempStr = c + "°C";
            }
        }
    }

    Sensors.Sensor {
        sensorId: "gpu/gpu0/temperature"
        updateRateLimit: root.gpuTempStr !== "" ? root.refreshMs : 0
        enabled: root.isWindowVisible && root.hwmonChecked && !root.hwmonGpuFound
        onValueChanged: {
            if (value !== undefined && !isNaN(value) && Number(value) > 0) {
                var g = Math.round(Number(value));
                root.gpuTempVal = g;
                root.gpuTempStr = g + "°C";
            }
        }
    }

    Plasma5Support.DataSource {
        id: systemInfoSource

        property bool inFlight: false

        function disconnectActive() {
            var active = connectedSources.slice();
            for (var i = 0; i < active.length; i++)
                disconnectSource(active[i]);
            inFlight = false;
        }

        function fetch() {
            if (inFlight || !root.isWindowVisible)
                return;

            inFlight = true;
            connectSource("read up _ < /proc/uptime 2>/dev/null || up=''; cpu_t=''; gpu_t=''; for d in /sys/class/hwmon/hwmon*; do read n < \"$d/name\" 2>/dev/null || continue; case \"$n\" in k10temp|coretemp|zenpower|zenergy) [ -z \"$cpu_t\" ] && { read cpu_t < \"$d/temp1_input\" 2>/dev/null || for tf in \"$d\"/temp*_input; do read cpu_t < \"$tf\" 2>/dev/null && break; done; } ;; amdgpu|radeon|nouveau|xe|i915) [ -z \"$gpu_t\" ] && { read gpu_t < \"$d/temp1_input\" 2>/dev/null || for tf in \"$d\"/temp*_input; do read gpu_t < \"$tf\" 2>/dev/null && break; done; } ;; esac; done; printf '%s|%s|%s\\n' \"$up\" \"$cpu_t\" \"$gpu_t\"");
        }

        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            inFlight = false;
            disconnectSource(source);
            if (!root.isWindowVisible)
                return;

            var stdout = (data["stdout"] || "").trim();
            var parts = stdout.split("|");
            if (parts.length >= 3) {
                if (root.uptimeDisplayMode !== 0) {
                    var upSec = parseFloat(parts[0]);
                    if (!isNaN(upSec) && upSec > 0)
                        root.systemUptimeStr = root.formatUptime(upSec);
                } else {
                    root.systemUptimeStr = "";
                }

                var cpuRaw = parseFloat(parts[1]);
                if (!isNaN(cpuRaw) && cpuRaw > 0) {
                    root.hwmonCpuFound = true;
                    var cpuC = Math.round(cpuRaw / 1000);
                    root.cpuTempVal = cpuC;
                    root.cpuTempStr = cpuC + "°C";
                } else {
                    root.hwmonCpuFound = false;
                }

                var gpuRaw = parseFloat(parts[2]);
                if (!isNaN(gpuRaw) && gpuRaw > 0) {
                    root.hwmonGpuFound = true;
                    var gpuC = Math.round(gpuRaw / 1000);
                    root.gpuTempVal = gpuC;
                    root.gpuTempStr = gpuC + "°C";
                } else {
                    root.hwmonGpuFound = false;
                }
            } else {
                root.hwmonCpuFound = false;
                root.hwmonGpuFound = false;
            }
            root.hwmonChecked = true;
        }
    }

    Plasma5Support.DataSource {
        id: vmSource

        property bool inFlight: false

        function disconnectActive() {
            var active = connectedSources.slice();
            for (var i = 0; i < active.length; i++)
                disconnectSource(active[i]);
            inFlight = false;
        }

        function fetchVMs() {
            if (inFlight || !root.isWindowVisible)
                return;

            inFlight = true;
            connectSource("python3 -c 'import os, json\npage_kb = os.sysconf(\"SC_PAGE_SIZE\") / 1024.0\nclk_tck = os.sysconf(\"SC_CLK_TCK\")\nvms = []\nfor e in os.scandir(\"/proc\"):\n    if not e.name.isdigit(): continue\n    pid = e.name\n    try:\n        with open(f\"/proc/{pid}/cmdline\", \"rb\") as f: raw = f.read()\n        if not raw: continue\n        argv = [a.decode(\"utf-8\", \"ignore\") for a in raw.rstrip(b\"\\x00\").split(b\"\\x00\")]\n        if not argv: continue\n        base = os.path.basename(argv[0]).lower()\n        if not base.startswith(\"qemu-system-\"): continue\n        with open(f\"/proc/{pid}/stat\", \"r\") as f: s = f.read()\n        ap = s[s.rfind(\")\") + 2:].split()\n        if len(ap) < 13: continue\n        ticks = int(ap[11]) + int(ap[12])\n        rss_kb = 0.0\n        try:\n            with open(f\"/proc/{pid}/statm\", \"r\") as f: sm = f.read().split()\n            if len(sm) >= 2: rss_kb = int(sm[1]) * page_kb\n        except (OSError, ValueError):\n            if len(ap) >= 22: rss_kb = int(ap[21]) * page_kb\n        vm_name = \"QEMU VM\"\n        for i, a in enumerate(argv[1:], 1):\n            if a == \"-name\" and i + 1 < len(argv):\n                val = argv[i + 1]\n                vm_name = val.split(\"guest=\", 1)[1].split(\",\", 1)[0] if \"guest=\" in val else val.split(\",\", 1)[0]\n                break\n            if a.startswith(\"-name=\"):\n                val = a[6:]\n                vm_name = val.split(\"guest=\", 1)[1].split(\",\", 1)[0] if \"guest=\" in val else val.split(\",\", 1)[0]\n                break\n        vms.append({\"pid\": int(pid), \"ticks\": ticks, \"rssKb\": rss_kb, \"name\": vm_name})\n    except (OSError, ValueError, IndexError): continue\nprint(json.dumps({\"clkTck\": clk_tck, \"vms\": vms}))' 2>/dev/null || true");
        }

        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            inFlight = false;
            disconnectSource(source);
            if (!root.isWindowVisible)
                return;

            var stdout = data["stdout"] || "";
            root.parseVMs(stdout);
        }
    }

    Plasma5Support.DataSource {
        id: desktopIconSource

        property bool inFlight: false

        function disconnectActive() {
            var active = connectedSources.slice();
            for (var i = 0; i < active.length; i++)
                disconnectSource(active[i]);
            inFlight = false;
        }

        function fetchIcons() {
            if (inFlight || !root.isWindowVisible)
                return;

            inFlight = true;
            connectSource("python3 -c 'import os, re, json, shlex\nskip = {\"sh\",\"bash\",\"zsh\",\"fish\",\"dash\",\"env\",\"python\",\"python3\",\"python2\",\"perl\",\"ruby\",\"node\",\"java\",\"flatpak\",\"gio\",\"xdg-open\",\"pkexec\",\"sudo\",\"systemd-run\",\"bwrap\",\"srt-bwrap\",\"firejail\",\"dwarfs\",\"fusermount\",\"fusermount3\",\"xdg-dbus-proxy\",\"zypak-helper\",\"zypak-sandbox\",\"zen\",\"zen-bin\",\"firefox\",\"firefox-bin\",\"chrome\",\"google-chrome\",\"chromium\",\"brave\",\"brave-browser\"}\ndata_home = os.environ.get(\"XDG_DATA_HOME\") or os.path.expanduser(\"~/.local/share\")\ndirs = [\"/usr/local/share/applications\", \"/usr/share/applications\", \"/var/lib/flatpak/exports/share/applications\", os.path.expanduser(\"~/.local/share/flatpak/exports/share/applications\"), os.path.join(data_home, \"applications\")]\nseen_dirs = set()\nwm_icons, exec_apps = {}, {}\nfor d in dirs:\n    if not d or d in seen_dirs or not os.path.isdir(d): continue\n    seen_dirs.add(d)\n    for root_dir, _, files in os.walk(d):\n        for fn in files:\n            if not fn.endswith(\".desktop\"): continue\n            path = os.path.join(root_dir, fn)\n            try:\n                with open(path, \"r\", encoding=\"utf-8\", errors=\"ignore\") as f: content = f.read()\n            except OSError: continue\n            sec = content.split(\"[Desktop Action\", 1)[0]\n            ic = re.search(r\"^Icon=(.*)$\", sec, re.M)\n            wm = re.search(r\"^StartupWMClass=(.*)$\", sec, re.M)\n            if wm and ic: wm_icons[wm.group(1).strip().lower()] = ic.group(1).strip()\n            if re.search(r\"^NoDisplay=true\", sec, re.M | re.I) or re.search(r\"^Hidden=true\", sec, re.M | re.I): continue\n            tp = re.search(r\"^Type=(.*)$\", sec, re.M)\n            if not tp or tp.group(1).strip() != \"Application\": continue\n            nm = re.search(r\"^Name=(.*)$\", sec, re.M)\n            ex = re.search(r\"^Exec=(.*)$\", sec, re.M)\n            if not (nm and ex): continue\n            try: parts = shlex.split(ex.group(1).strip())\n            except ValueError: parts = ex.group(1).strip().split()\n            idx = 0\n            if parts and os.path.basename(parts[0]) == \"env\":\n                idx = 1\n                while idx < len(parts) and \"=\" in parts[idx]: idx += 1\n            if idx >= len(parts): continue\n            base = os.path.basename(parts[idx]).lower()\n            if base in skip or base.startswith(\"%\"): continue\n            exec_apps[base] = {\"name\": nm.group(1).strip(), \"icon\": ic.group(1).strip() if ic else \"application-x-executable\"}\nprint(json.dumps({\"ok\": True, \"wmIcons\": wm_icons, \"execApps\": exec_apps}))' 2>/dev/null || echo \"{}\"" );
        }

        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            inFlight = false;
            disconnectSource(source);
            if (!root.isWindowVisible)
                return;

            try {
                var parsed = JSON.parse((data["stdout"] || "{}").trim() || "{}");
                if (parsed && typeof parsed === "object" && parsed.ok === true) {
                    root.cachedDesktopIcons = parsed.wmIcons || ({});
                    root.cachedDesktopApps = parsed.execApps || ({});
                    root.desktopIconsLoaded = true;
                }
            } catch (e) {}
            if (root.isWindowVisible) {
                browserProfileSource.fetchBrowserProfiles();
                root.rebuildRows();
            }
        }
    }

    Plasma5Support.DataSource {
        id: browserProfileSource

        property bool inFlight: false

        function disconnectActive() {
            var active = connectedSources.slice();
            for (var i = 0; i < active.length; i++)
                disconnectSource(active[i]);
            inFlight = false;
        }

        function fetchBrowserProfiles() {
            if (inFlight || !root.isWindowVisible)
                return;

            inFlight = true;
            var now = Date.now();
            var needPss = (root.lastPssPollTime <= 0 || (now - root.lastPssPollTime) >= 10000) ? "1" : "0";
            var baseList = Object.keys(root.cachedDesktopApps || {}).filter(function(k) { return /^[a-z0-9._+-]+$/.test(k); }).join(",");
            connectSource("python3 -c 'import os, sys, json\nneed_pss = (sys.argv[1] == \"1\") if len(sys.argv) > 1 else True\ndesk = set(sys.argv[2].split(\",\")) - {\"\"} if len(sys.argv) > 2 else set()\nnames = {\"firefox\",\"firefox-bin\",\"chrome\",\"google-chrome\",\"chromium\",\"brave\",\"brave-browser\"}\nwrappers = {\"bwrap\",\"srt-bwrap\",\"xdg-dbus-proxy\",\"firejail\",\"dwarfs\",\"fusermount\",\"fusermount3\",\"zypak-helper\",\"zypak-sandbox\"}\npage_kb = os.sysconf(\"SC_PAGE_SIZE\") / 1024.0\nclk_tck = os.sysconf(\"SC_CLK_TCK\")\nprocs, apps, wrap = [], [], []\nfor e in os.scandir(\"/proc\"):\n    if not e.name.isdigit(): continue\n    pid = e.name\n    try:\n        with open(f\"/proc/{pid}/cmdline\", \"rb\") as f: raw = f.read()\n        if not raw:\n            with open(f\"/proc/{pid}/stat\", \"r\") as f: s = f.read()\n            ap = s[s.rfind(\")\") + 2:].split()\n            if ap and ap[0] == \"Z\": wrap.append(pid)\n            continue\n        argv = [a.decode(\"utf-8\", \"ignore\") for a in raw.rstrip(b\"\\x00\").split(b\"\\x00\")]\n        if len(argv) == 1 and (\" -contentproc\" in argv[0] or \" --type=\" in argv[0]):\n            sp = \" -contentproc\" if \" -contentproc\" in argv[0] else \" --type=\"\n            h, t = argv[0].split(sp, 1)\n            argv = [h] + (sp.lstrip() + t).split()\n        exe = argv[0].lower() if argv else \"\"\n        base = exe.rsplit(\"/\", 1)[-1]\n        if base in wrappers or base.startswith(\"glycin-\"):\n            wrap.append(pid)\n            continue\n        is_zen = (\"/zen/\" in exe or base in (\"zen\", \"zen-bin\") or base.startswith((\"zen-\", \"zen.\")))\n        is_browser = is_zen or (base in names)\n        is_desk = (not is_browser and base in desk)\n        if not (is_browser or is_desk): continue\n        with open(f\"/proc/{pid}/stat\", \"r\") as f: s = f.read()\n        ap = s[s.rfind(\")\") + 2:].split()\n        if len(ap) < 20: continue\n        ppid = int(ap[1])\n        ticks = int(ap[11]) + int(ap[12])\n        start_t = ap[19]\n        rss_kb = 0.0\n        try:\n            with open(f\"/proc/{pid}/statm\", \"r\") as f: sm = f.read().split()\n            if len(sm) >= 2: rss_kb = int(sm[1]) * page_kb\n        except (OSError, ValueError):\n            if len(ap) >= 22: rss_kb = int(ap[21]) * page_kb\n        pss_kb = -1.0\n        if need_pss:\n            try:\n                with open(f\"/proc/{pid}/smaps_rollup\", \"r\") as f:\n                    for line in f:\n                        if line.startswith(\"Pss:\"):\n                            pss_kb = float(line.split()[1]); break\n            except (OSError, ValueError, IndexError):\n                pss_kb = rss_kb\n        if is_browser:\n            is_child = any(a == \"-contentproc\" or a.startswith(\"--type=\") for a in argv[1:])\n            if not is_child:\n                name_arg = \"\"\n                p_arg = \"\"\n                prof_arg = \"\"\n                i = 1\n                n = len(argv)\n                while i < n:\n                    a = argv[i]\n                    if a == \"--name\" and i + 1 < n and not name_arg:\n                        name_arg = argv[i + 1]; i += 2; continue\n                    if a.startswith(\"--name=\") and not name_arg:\n                        name_arg = a[7:]\n                    elif a == \"-P\" and i + 1 < n and not p_arg:\n                        p_arg = argv[i + 1]; i += 2; continue\n                    elif a.startswith(\"-P=\") and not p_arg:\n                        p_arg = a[3:]\n                    elif a in (\"-profile\", \"--profile\") and i + 1 < n and not prof_arg:\n                        prof_arg = argv[i + 1]; i += 2; continue\n                    elif a.startswith(\"-profile=\") and not prof_arg:\n                        prof_arg = a[9:]\n                    elif a.startswith(\"--profile=\") and not prof_arg:\n                        prof_arg = a[10:]\n                    i += 1\n                procs.append([int(pid), ppid, ticks, start_t, rss_kb, pss_kb, exe, 0, 0, name_arg, p_arg, prof_arg])\n            else:\n                parent_arg = 0\n                i = 1\n                n = len(argv)\n                while i < n:\n                    a = argv[i]\n                    if a == \"-parentPid\" and i + 1 < n:\n                        try: parent_arg = int(argv[i + 1])\n                        except ValueError: pass\n                        i += 2; continue\n                    if a.startswith(\"-parentPid=\"):\n                        try: parent_arg = int(a[11:])\n                        except ValueError: pass\n                    i += 1\n                procs.append([int(pid), ppid, ticks, start_t, rss_kb, pss_kb, exe, 1, parent_arg, \"\", \"\", \"\"])\n        else:\n            apps.append([int(pid), ppid, ticks, start_t, rss_kb, pss_kb, base])\n    except (OSError, ValueError, IndexError): continue\nprint(json.dumps({\"clkTck\": clk_tck, \"needPss\": need_pss, \"wrappers\": wrap, \"apps\": apps, \"browsers\": procs}))' " + needPss + " '" + baseList + "' 2>/dev/null || true");
        }

        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            inFlight = false;
            disconnectSource(source);
            if (!root.isWindowVisible)
                return;

            var stdout = data["stdout"] || "";
            root.parseBrowserProfiles(stdout);
        }
    }

    // ---------- UI ----------
    ColumnLayout {
        id: mainLayout

        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            id: topInfoRow

            Layout.fillWidth: true
            visible: root.showTopInfoBar
            Layout.leftMargin: Kirigami.Units.smallSpacing * 2
            Layout.rightMargin: Kirigami.Units.smallSpacing * 2 + (Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 2) / 2

            InfoMetric {
                id: uptimeLabel

                visible: root.uptimeDisplayMode === 1 && root.systemUptimeStr !== ""
                nameText: i18n("Uptime:")
                valueText: root.systemUptimeStr
                valueColor: root.uptimeDataColor
            }

            Item {
                Layout.fillWidth: true
            }

            RowLayout {
                id: tempsGroup

                visible: root.showTopInfoBar
                spacing: Kirigami.Units.largeSpacing

                InfoMetric {
                    id: cpuTempMetric

                    visible: root.cpuTempStr !== ""
                    nameText: i18n("CPU:")
                    valueText: root.cpuTempStr
                    valueColor: root.tempColorForValue(root.cpuTempVal)
                }

                InfoMetric {
                    id: gpuTempMetric

                    visible: root.gpuTempStr !== ""
                    nameText: i18n("GPU:")
                    valueText: root.gpuTempStr
                    valueColor: root.tempColorForValue(root.gpuTempVal)
                }

            }

        }

        RowLayout {
            spacing: Kirigami.Units.smallSpacing
            Layout.fillWidth: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 1.8
            Layout.leftMargin: Kirigami.Units.smallSpacing * 2
            Layout.rightMargin: Kirigami.Units.smallSpacing * 2

            SortHeader {
                id: nameHeader

                Layout.fillWidth: true
                label: i18n("Process Name")
                col: "name"
                alignment: Qt.AlignLeft
                extraText: ""
                onSortClicked: {
                    if (root.sortColumn === "name") {
                        root.sortAscending = !root.sortAscending;
                    } else {
                        root.sortColumn = "name";
                        root.sortAscending = false;
                    }
                }
            }

            SortHeader {
                Layout.preferredWidth: root.cpuWidth
                label: i18n("CPU")
                col: "cpu"
                alignment: Qt.AlignRight
                onSortClicked: {
                    if (root.sortColumn === "cpu") {
                        root.sortAscending = !root.sortAscending;
                    } else {
                        root.sortColumn = "cpu";
                        root.sortAscending = false;
                    }
                }
            }

            SortHeader {
                Layout.preferredWidth: root.memWidth
                label: i18n("Memory")
                col: "mem"
                alignment: Qt.AlignRight
                onSortClicked: {
                    if (root.sortColumn === "mem") {
                        root.sortAscending = !root.sortAscending;
                    } else {
                        root.sortColumn = "mem";
                        root.sortAscending = false;
                    }
                }
            }

            Item {
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
            }

        }

        ListView {
            id: listView

            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: rowsModel
            spacing: 0

            QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                id: vertScrollBar

                policy: QQC2.ScrollBar.AsNeeded
            }

            Kirigami.PlaceholderMessage {
                anchors.centerIn: parent
                width: parent.width - Kirigami.Units.gridUnit * 4
                visible: rowsModel.count === 0
                icon.name: "application-x-executable"
                text: i18n("No running applications found")
            }

            delegate: Item {
                id: delegateRoot

                required property int index
                required property string rowId
                required property string appName
                required property string iconName
                required property string cpuFmt
                required property string memFmt
                required property int pidCount

                width: listView.width
                height: Math.max(Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 4, row.implicitHeight)
                Component.onCompleted: {
                    if (delegateRoot.index === 0 || row.implicitHeight > root.measuredRowH)
                        root.measuredRowH = Math.ceil(row.implicitHeight);
                }

                HoverHandler {
                    id: delegateHover
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: 2
                    anchors.rightMargin: 2
                    color: Kirigami.Theme.highlightColor
                    opacity: delegateHover.hovered ? 0.08 : 0
                    radius: 4

                    Behavior on opacity {
                        NumberAnimation {
                            duration: 100
                        }

                    }

                }

                RowLayout {
                    id: row

                    anchors.fill: parent
                    anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                    anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                    spacing: Kirigami.Units.smallSpacing
                    onImplicitHeightChanged: {
                        if (implicitHeight > 0 && (delegateRoot.index === 0 || implicitHeight > root.measuredRowH))
                            root.measuredRowH = Math.ceil(implicitHeight);
                    }

                    Kirigami.Icon {
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small
                        Layout.preferredHeight: Kirigami.Units.iconSizes.small
                        source: delegateRoot.iconName
                    }

                    QQC2.Label {
                        Layout.fillWidth: true
                        text: delegateRoot.appName || i18n("Unknown")
                        elide: Text.ElideRight
                        font.weight: Font.Medium
                    }

                    QQC2.Label {
                        Layout.preferredWidth: root.cpuWidth
                        text: delegateRoot.cpuFmt
                        horizontalAlignment: Text.AlignRight
                        font.features: {
                            "tnum": 1
                        }
                    }

                    QQC2.Label {
                        Layout.preferredWidth: root.memWidth
                        text: delegateRoot.memFmt
                        horizontalAlignment: Text.AlignRight
                        font.features: {
                            "tnum": 1
                        }
                    }

                    QQC2.ToolButton {
                        Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 2
                        Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 2
                        icon.width: Kirigami.Units.iconSizes.smallMedium
                        icon.height: Kirigami.Units.iconSizes.smallMedium
                        icon.name: "process-stop"
                        display: QQC2.AbstractButton.IconOnly
                        text: i18n("Stop process")
                        enabled: delegateRoot.pidCount > 0
                        QQC2.ToolTip.text: i18n("Stop process")
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        onClicked: {
                            var targetPids = root.rowPidsById[delegateRoot.rowId] || [];
                            if (targetPids.length > 0) {
                                killDialog.targetAppName = delegateRoot.appName || i18n("Unknown");
                                killDialog.pids = targetPids.slice();
                                killDialog.open();
                            }
                        }
                    }

                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: Kirigami.Theme.textColor
                    opacity: 0.15
                }

            }

        }

        RowLayout {
            id: bottomStatusBar

            Layout.fillWidth: true
            visible: root.showBottomStatusBar
            Layout.leftMargin: Kirigami.Units.smallSpacing * 2
            Layout.rightMargin: Kirigami.Units.smallSpacing * 2

            InfoMetric {
                id: bottomUptimeMetric

                nameText: i18n("Uptime:")
                valueText: root.systemUptimeStr
                valueColor: root.uptimeDataColor
            }

            Item {
                Layout.fillWidth: true
            }
        }

    }

    Kirigami.PromptDialog {
        id: killDialog

        property string targetAppName: ""
        property var pids: []

        title: i18n("Stop %1?", targetAppName || i18n("Process"))
        subtitle: i18np("Choose how to stop %2 (%1 process).", "Choose how to stop %2 (%1 processes).", pids.length, targetAppName || i18n("this application"))
        standardButtons: Kirigami.Dialog.Cancel
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Terminate")
                icon.name: "process-stop"
                onTriggered: {
                    if (killDialog.pids && killDialog.pids.length > 0)
                        processController.sendSignal(killDialog.pids, 15);

                    killDialog.close();
                }
            },
            Kirigami.Action {
                text: i18n("Force Kill")
                icon.name: "edit-delete"
                onTriggered: {
                    if (killDialog.pids && killDialog.pids.length > 0)
                        processController.sendSignal(killDialog.pids, 9);

                    killDialog.close();
                }
            }
        ]
    }

    component InfoMetric: RowLayout {
        id: metricRoot

        property string nameText: ""
        property string valueText: ""
        property color valueColor: Kirigami.Theme.highlightColor

        spacing: Kirigami.Units.smallSpacing

        QQC2.Label {
            text: metricRoot.nameText
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
            font.italic: true
            color: Kirigami.Theme.textColor
            opacity: 0.78
        }

        QQC2.Label {
            text: metricRoot.valueText
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
            font.weight: Font.DemiBold
            font.features: {
                "tnum": 1
            }
            color: metricRoot.valueColor
        }

    }

    component SortHeader: Item {
        property string label: ""
        property string col: ""
        property int alignment: Qt.AlignLeft
        property string extraText: ""
        property color extraColor: Kirigami.Theme.textColor

        signal sortClicked()

        implicitHeight: Kirigami.Units.gridUnit * 1.8

        Rectangle {
            anchors.fill: parent
            color: Kirigami.Theme.highlightColor
            opacity: mouseArea.pressed ? 0.22 : (mouseArea.containsMouse ? 0.14 : 0)
            radius: 4

            Behavior on opacity {
                NumberAnimation {
                    duration: 150
                }

            }

        }

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: alignment === Qt.AlignLeft ? Kirigami.Units.smallSpacing * 2 : 0
            anchors.rightMargin: alignment === Qt.AlignRight ? Kirigami.Units.smallSpacing * 2 : 0
            spacing: Kirigami.Units.smallSpacing

            Item {
                Layout.fillWidth: true
                visible: alignment === Qt.AlignRight
            }

            RowLayout {
                spacing: Kirigami.Units.smallSpacing
                Layout.alignment: alignment

                QQC2.Label {
                    text: label
                    color: Kirigami.Theme.textColor
                    font.bold: true
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.95
                }

                QQC2.Label {
                    text: (root.sortColumn === col) ? (root.sortAscending ? "▲" : "▼") : ""
                    color: Kirigami.Theme.textColor
                    opacity: 0.9
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.8
                    visible: root.sortColumn === col
                }

            }

            Item {
                Layout.fillWidth: true
                visible: alignment === Qt.AlignLeft && extraText !== ""
            }

            QQC2.Label {
                text: extraText
                visible: extraText !== ""
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.85
                font.italic: true
                color: extraColor
                opacity: 0.9
            }

        }

        MouseArea {
            id: mouseArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sortClicked()
        }

    }

}
