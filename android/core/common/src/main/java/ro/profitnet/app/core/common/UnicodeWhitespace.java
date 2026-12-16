package ro.profitnet.app.core.common;

/**
 * The Unicode {@code White_Space} property, spelled out so that the result is the same on every
 * runtime (and the same as on the other platforms; see {@code api/test-vectors}). It includes
 * the no-break spaces (U+00A0, U+202F) that {@link String#trim()} and
 * {@link Character#isWhitespace(int)} leave out, and excludes zero-width characters.
 */
public final class UnicodeWhitespace {

    private UnicodeWhitespace() {
    }

    public static boolean isWhitespace(int codePoint) {
        return (codePoint >= 0x0009 && codePoint <= 0x000D)
                || codePoint == 0x0020
                || codePoint == 0x0085
                || codePoint == 0x00A0
                || codePoint == 0x1680
                || (codePoint >= 0x2000 && codePoint <= 0x200A)
                || codePoint == 0x2028
                || codePoint == 0x2029
                || codePoint == 0x202F
                || codePoint == 0x205F
                || codePoint == 0x3000;
    }

    /** Removes leading and trailing whitespace. */
    public static String trim(String input) {
        int start = 0;
        int end = input.length();
        while (start < end) {
            int codePoint = input.codePointAt(start);
            if (!isWhitespace(codePoint)) {
                break;
            }
            start += Character.charCount(codePoint);
        }
        while (end > start) {
            int codePoint = input.codePointBefore(end);
            if (!isWhitespace(codePoint)) {
                break;
            }
            end -= Character.charCount(codePoint);
        }
        return input.substring(start, end);
    }

    /** Removes every whitespace character, wherever it is. */
    public static String removeAll(String input) {
        StringBuilder result = new StringBuilder(input.length());
        int index = 0;
        while (index < input.length()) {
            int codePoint = input.codePointAt(index);
            if (!isWhitespace(codePoint)) {
                result.appendCodePoint(codePoint);
            }
            index += Character.charCount(codePoint);
        }
        return result.toString();
    }
}
