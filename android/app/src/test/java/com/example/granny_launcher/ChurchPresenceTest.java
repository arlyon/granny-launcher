package com.example.granny_launcher;

import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

/** Dependency-free native regression tests; runnable with javac/java without an Android SDK. */
public final class ChurchPresenceTest {
    private static void check(boolean result, String message) {
        if (!result) throw new AssertionError(message);
    }

    public static void main(String[] args) {
        Set<String> configured = new HashSet<>(Arrays.asList("a", "b"));
        Map<String, ChurchPresence.State> state = Collections.emptyMap();
        check(!ChurchPresence.isActive(true, configured, state), "Unknown is not inside");
        state = ChurchPresence.transition(configured, state, Arrays.asList("a", "b"), true, 10);
        check(ChurchPresence.isActive(true, configured, state), "Entering activates DND");
        check(!ChurchPresence.isActive(false, configured, state), "Disabled releases DND");
        state = ChurchPresence.transition(configured, state, Arrays.asList("a"), false, 20);
        check(ChurchPresence.isActive(true, configured, state), "Leaving one overlap keeps DND");
        state = ChurchPresence.transition(configured, state, Arrays.asList("b"), false, 30);
        check(!ChurchPresence.isActive(true, configured, state), "Leaving last releases DND");
        state = ChurchPresence.transition(configured, state, Arrays.asList("b"), true, 15);
        check(!ChurchPresence.isActive(true, configured, state), "Late enter cannot undo a newer exit");
        state = ChurchPresence.transition(configured, state, Arrays.asList("b"), false, 30);
        check(!ChurchPresence.isActive(true, configured, state), "Duplicate events are idempotent");
        state = ChurchPresence.transition(configured, state, Arrays.asList("deleted"), true, 40);
        check(!state.containsKey("deleted"), "Deleted/old geometry event is ignored");
        state = ChurchPresence.transition(configured, state, Arrays.asList("a"), true, 50);
        check(!ChurchPresence.isActive(true, Collections.singleton("b"), state),
                "Removing active place releases its contribution");
        state = ChurchPresence.transition(Collections.singleton("new-generation"), state,
                Arrays.asList("a"), true, 60);
        check(state.isEmpty(), "Rearming rejects queued callbacks and prunes old membership");
        System.out.println("ChurchPresence: all regression checks passed");
    }
}
