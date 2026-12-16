package ro.profitnet.app.core.common;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.function.Function;

import org.junit.Test;

/**
 * Runs the validation rules against the vectors shared by the three clients
 * ({@code api/test-vectors}). The directory is passed in through the
 * {@code profitnet.testVectorsDir} system property by the Gradle build.
 */
public class SharedTestVectorsTest {

    @Test
    public void displayNameValidatorMatchesEverySharedVector() throws IOException {
        assertVectors("display_name.json", DisplayNameValidator::normalize);
    }

    @Test
    public void phoneNumberNormalizerMatchesEverySharedVector() throws IOException {
        assertVectors("phone_number.json", PhoneNumberNormalizer::normalize);
    }

    private static void assertVectors(String fileName, Function<String, String> rule)
            throws IOException {
        JsonArray cases = JsonParser.parseString(read(fileName)).getAsJsonObject()
                .getAsJsonArray("cases");
        assertTrue(fileName + " has no cases", cases.size() > 0);
        for (JsonElement element : cases) {
            JsonObject vector = element.getAsJsonObject();
            String input = vector.get("input").getAsString();
            JsonElement normalized = vector.get("normalized");
            String expected = normalized == null || normalized.isJsonNull()
                    ? null
                    : normalized.getAsString();
            assertEquals(fileName + ", input " + escape(input), expected, rule.apply(input));
        }
    }

    private static String read(String fileName) throws IOException {
        String dir = System.getProperty("profitnet.testVectorsDir");
        if (dir == null) {
            throw new IllegalStateException(
                    "profitnet.testVectorsDir is not set; run the tests through Gradle");
        }
        Path file = Paths.get(dir).resolve(fileName);
        return new String(Files.readAllBytes(file), StandardCharsets.UTF_8);
    }

    /** Shows invisible characters in failure messages. */
    private static String escape(String input) {
        StringBuilder result = new StringBuilder("\"");
        input.codePoints().forEach(codePoint -> {
            if (codePoint > 0x20 && codePoint < 0x7F) {
                result.appendCodePoint(codePoint);
            } else {
                result.append(String.format("\\u{%04X}", codePoint));
            }
        });
        return result.append('"').toString();
    }
}
