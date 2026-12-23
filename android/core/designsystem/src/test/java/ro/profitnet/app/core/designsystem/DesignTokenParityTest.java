package ro.profitnet.app.core.designsystem;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.junit.Test;

/**
 * The colours and fonts of this module must be exact copies of {@code design/tokens.json} and
 * {@code design/fonts} (docs IMPROVEMENTS X-15). The directories are passed in by the Gradle
 * build through system properties.
 */
public class DesignTokenParityTest {

    private static final Pattern COLOR =
            Pattern.compile("<color name=\"([a-z_]+)\">(#[0-9A-Fa-f]{6,8})</color>");
    private static final String PREFIX = "livada_";

    @Test
    public void lightColorsMatchTheTokens() throws IOException {
        assertPalette("light", "dark", "values/colors.xml");
    }

    @Test
    public void darkColorsMatchTheTokens() throws IOException {
        assertPalette("dark", "light", "values-night/colors.xml");
    }

    @Test
    public void fontsAreTheDesignFonts() throws IOException {
        Path fonts = designDir().resolve("fonts");
        Path res = resDir().resolve("font");
        assertSameBytes(fonts.resolve("Manrope-Medium.ttf"), res.resolve("manrope_medium.ttf"));
        assertSameBytes(fonts.resolve("Manrope-SemiBold.ttf"),
                res.resolve("manrope_semibold.ttf"));
        assertSameBytes(fonts.resolve("Manrope-Bold.ttf"), res.resolve("manrope_bold.ttf"));
        assertSameBytes(fonts.resolve("OFL.txt"), path("profitnet.fontLicenseFile"));
    }

    private static void assertPalette(String mode, String oppositeMode, String file)
            throws IOException {
        JsonObject colors = tokens().getAsJsonObject("color");
        Map<String, String> expected = new TreeMap<>();
        for (Map.Entry<String, JsonElement> token : colors.getAsJsonObject(mode).entrySet()) {
            expected.put(PREFIX + snakeCase(token.getKey()), normalize(token.getValue()
                    .getAsString()));
        }
        // Inverse roles (snackbars) are taken from the opposite mode.
        JsonObject opposite = colors.getAsJsonObject(oppositeMode);
        expected.put(PREFIX + "inverse_surface", normalize(opposite.get("surface").getAsString()));
        expected.put(PREFIX + "inverse_on_surface",
                normalize(opposite.get("onSurface").getAsString()));
        expected.put(PREFIX + "inverse_primary", normalize(opposite.get("primary").getAsString()));

        Map<String, String> actual = new TreeMap<>();
        Matcher matcher = COLOR.matcher(read(resDir().resolve(file)));
        while (matcher.find()) {
            actual.put(matcher.group(1), normalize(matcher.group(2)));
        }
        assertFalse(file + " has no colours", actual.isEmpty());
        assertEquals(file + " differs from design/tokens.json (" + mode + ")", expected, actual);
    }

    private static String snakeCase(String camelCase) {
        return camelCase.replaceAll("([a-z0-9])([A-Z])", "$1_$2").toLowerCase(Locale.ROOT);
    }

    private static String normalize(String hex) {
        return hex.toUpperCase(Locale.ROOT);
    }

    private static void assertSameBytes(Path expected, Path actual) throws IOException {
        assertArrayEquals(actual + " is not a copy of " + expected,
                Files.readAllBytes(expected), Files.readAllBytes(actual));
    }

    private static JsonObject tokens() throws IOException {
        return JsonParser.parseString(read(designDir().resolve("tokens.json"))).getAsJsonObject();
    }

    private static String read(Path file) throws IOException {
        return new String(Files.readAllBytes(file), StandardCharsets.UTF_8);
    }

    private static Path designDir() {
        return path("profitnet.designDir");
    }

    private static Path resDir() {
        return path("profitnet.designsystemResDir");
    }

    private static Path path(String property) {
        String value = System.getProperty(property);
        if (value == null) {
            throw new IllegalStateException(property + " is not set; run the tests through Gradle");
        }
        return Paths.get(value);
    }
}
