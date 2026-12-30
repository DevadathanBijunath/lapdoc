package io.github.devadathanbijunath.lapdoc;

import java.util.ArrayList;
import java.util.List;

/** What was read from the phone. A null, or a list called missing, means "couldn't check", never "fine". */
final class Facts {
    static final class App {
        String name, id; long bytes, updated; boolean onCard, removable; Boolean fromStore; int opened, closedAtOnce;
        App(String name, String id) { this.name = name; this.id = id; }
    }
    enum Web { WORKS, BROKEN, OFF, MISSING, UNKNOWN }

    String model = "", release = ""; int sdk;
    Long free, total; boolean storageLow;
    Long memory, memoryFree; boolean memoryLow;
    Web web = Web.UNKNOWN; String webId, webVersion; int webMajor; long webUpdated;
    Web google = Web.UNKNOWN; long googleUpdated;
    boolean only32, clockWrong, forgetsApps, saver; Boolean batteryBad; Double heat; Integer thermal; double daysOn; String patch;
    boolean canSeeUse; final List<App> apps = new ArrayList<>();
}
