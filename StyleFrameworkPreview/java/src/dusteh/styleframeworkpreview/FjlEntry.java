package dusteh.styleframeworkpreview;

import com.fadedmods.fjl.api.FJLContext;
import com.fadedmods.fjl.api.FJLPlugin;

/**
 * Faded Java Loader's entry point (META-INF/faded-java-mod.json). FJL loads a jar carrying that manifest as its own
 * plugin, not through its ZombieBuddy shim, and needs an FJLPlugin to call; this one does what ZombieBuddy's
 * Main.main does. Under ZombieBuddy this class is never loaded, so the FJL API it names needn't be there.
 */
public final class FjlEntry implements FJLPlugin {
    @Override
    public void onLoad(FJLContext context) {
        Main.expose();
        context.getLogger().info("[StyleFrameworkPreview] event=loaded loader=fjl");
    }
}
