package dusteh.styleframeworkpreview;

import me.zed_0xff.zombie_buddy.Exposer;

/**
 * ZombieBuddy entry point (mod.info's javaJarFile= and javaPkgName=). Exposes the preview helper (Preview) to Lua
 * through ZombieBuddy's public Exposer API.
 */
public final class Main {
    private Main() {
    }

    /** Hands Lua the preview helper: StyleFrameworkPreview.dress(...), .isAvailable(). */
    public static void expose() {
        Exposer.exposeClass(Preview.class);
    }

    public static void main(String[] args) {
        expose();
        System.out.println("[StyleFrameworkPreview] event=loaded loader=zombiebuddy");
    }
}
