package dusteh.styleframeworkpreview;

import java.lang.reflect.Field;
import java.lang.reflect.Method;

import me.zed_0xff.zombie_buddy.Exposer;
import zombie.characters.IsoGameCharacter;
import zombie.core.skinnedmodel.advancedanimation.AnimatedModel;
import zombie.vehicles.UI3DScene;

/**
 * Dresses a character of the game's 3D scene (UI3DScene, the scene Style Framework's chain editor previews moves in)
 * as a real character: their body, skin, hair, beard, clothes and the items on their belt and back.
 *
 * The scene's own characters are a fixed mannequin, and Lua can't reach their model. This finds the scene's character
 * by its id and hands its model the character, with the model's own public setCharacter (as the game's character
 * screen preview does with its model). Nothing of the game's is patched; the scene and its character are reached by
 * reflection, since they aren't public. Held items aren't part of it: the scene places those itself.
 *
 * Lua: StyleFrameworkPreview.dress(scene, id, character), with scene the UI3DScene (an ISUI3DScene's javaObject).
 */
@Exposer.LuaClass(name = "StyleFrameworkPreview")
public final class Preview {
    private static Method findObject;
    private static Field animatedModel;
    private static String broken;

    private Preview() {
    }

    private static synchronized boolean resolve() {
        if (findObject != null) {
            return true;
        }
        if (broken != null) {
            return false;
        }
        try {
            findObject = UI3DScene.class.getDeclaredMethod("getSceneObjectById", String.class, boolean.class);
            findObject.setAccessible(true);
            Class<?> character = Class.forName("zombie.vehicles.UI3DScene$SceneCharacter");
            animatedModel = character.getDeclaredField("animatedModel");
            animatedModel.setAccessible(true);
            return true;
        } catch (ReflectiveOperationException | RuntimeException e) {
            findObject = null;
            broken = e.toString();
            System.out.println("[StyleFrameworkPreview] event=unavailable reason=\"" + broken + "\"");
            return false;
        }
    }

    /** Dresses the scene's character `id` as `character`; false if the scene has no such character. */
    public static boolean dress(UI3DScene scene, String id, IsoGameCharacter character) {
        if (scene == null || id == null || character == null || !resolve()) {
            return false;
        }
        try {
            Object object = findObject.invoke(scene, id, false);
            if (object == null || !animatedModel.getDeclaringClass().isInstance(object)) {
                return false;
            }
            AnimatedModel model = (AnimatedModel) animatedModel.get(object);
            model.setCharacter(character);
            return true;
        } catch (ReflectiveOperationException | RuntimeException e) {
            System.out.println("[StyleFrameworkPreview] event=dress_failed id=" + id + " reason=\"" + e + "\"");
            return false;
        }
    }

    /** Whether the helper can reach the scene's characters in this version of the game. */
    public static boolean isAvailable() {
        return resolve();
    }
}
