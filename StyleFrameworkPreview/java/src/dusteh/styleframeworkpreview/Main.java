package dusteh.styleframeworkpreview;

import me.zed_0xff.zombie_buddy.Exposer;

/** ZombieBuddy's entry point: hands Lua the preview helper (Preview), and says the jar loaded. */
public final class Main {
    private Main() {
    }

    public static void main(String[] args) {
        Exposer.exposeClass(Preview.class);
        System.out.println("[StyleFrameworkPreview] event=loaded");
    }
}
