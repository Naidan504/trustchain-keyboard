package mn.trustchain.keyboard

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

/** Same answers as the reference model: `python3 tools/autocorrect.py fix spec/layout.json баына ...` */
class AutocorrectTest {
    private val layout = Layout.parse(File("src/main/assets/layout.json").readText())
    private val ac = Autocorrect(layout.letters.take(3).map { r -> r.filter { it.type == KeyDef.Type.CHAR } },
        File("src/main/assets/words.tsv").readText())

    @Test fun neighbourKeysAreFixed() {
        assertEquals("байна", ac.fix("баына"))
        assertEquals("дэлгүүр", ac.fix("дэлгүүо"))
        assertEquals("өнөөдөр", ac.fix("өнөөлөр"))
        assertEquals("ирээдүйд", ac.fix("ирээдүыд"))
    }

    @Test fun parentKeyGivesTheHiddenLetter() = assertEquals("кино", ac.fix("еино"))

    @Test fun rightWordsAndCaseAreKept() {
        assertEquals(null, ac.fix("сайн"))
        assertEquals("Байна", ac.fix("Баына"))
    }
}
