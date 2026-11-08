package com.example.granny_launcher;

import java.util.HashMap;
import java.util.Map;
import java.util.Set;

/** Pure membership logic, independent of Android services and JSON persistence. */
public final class ChurchPresence {
    private ChurchPresence() {}

    public static final class State {
        public final boolean inside;
        public final long timestamp;

        public State(boolean inside, long timestamp) {
            this.inside = inside;
            this.timestamp = timestamp;
        }
    }

    public static boolean isActive(boolean enabled, Set<String> configured,
            Map<String, State> membership) {
        if (!enabled) return false;
        for (String id : configured) {
            State state = membership.get(id);
            if (state != null && state.inside) return true;
        }
        return false;
    }

    public static Map<String, State> transition(Set<String> configured,
            Map<String, State> previous, Iterable<String> changed,
            boolean inside, long timestamp) {
        Map<String, State> next = new HashMap<>();
        for (String id : configured) {
            if (previous.containsKey(id)) next.put(id, previous.get(id));
        }
        for (String id : changed) {
            if (!configured.contains(id)) continue;
            State old = next.get(id);
            if (old == null || old.timestamp <= timestamp) {
                next.put(id, new State(inside, timestamp));
            }
        }
        return next;
    }
}
