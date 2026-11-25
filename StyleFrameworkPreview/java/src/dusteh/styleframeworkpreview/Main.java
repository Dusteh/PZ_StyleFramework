package dusteh.styleframeworkpreview;

import me.zed_0xff.zombie_buddy.Exposer;

/**
 * The jar's two ways in, one exposure. ZombieBuddy calls main (mod.info's javaJarFile= and javaPkgName=); Faded Java
 * Loader loads the jar as its own plugin from META-INF/faded-java-mod.json and calls FjlEntry. Either way, Lua gets
 * the preview helper (Preview) through ZombieBuddy's public Exposer API, which FJL provides too.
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
