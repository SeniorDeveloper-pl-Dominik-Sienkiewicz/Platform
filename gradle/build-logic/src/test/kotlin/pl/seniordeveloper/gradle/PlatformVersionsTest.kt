package pl.seniordeveloper.gradle

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.File

/**
 * Wersje, które convention pluginy narzucają konsumentom, pochodzą z kanonu przez wygenerowany PlatformVersions
 * (L-2): stałe równają się katalogowi, a źródła convention pluginów nie zawierają już literału wersji, który
 * mógłby się z nim rozjechać.
 */
class PlatformVersionsTest {
	private val conventions =
		listOf(
			"platform.javaConventions",
			"platform.qualityConventions",
			"platform.springModulithConventions",
			"platform.nullnessConventions",
		).associateWith { File(System.getProperty(it)).readText() }

	@Test
	fun `every generated constant equals its catalog entry`() {
		val generated =
			mapOf(
				"java" to PlatformVersions.JAVA.toString(),
				"googleJavaFormat" to PlatformVersions.GOOGLE_JAVA_FORMAT,
				"checkstyle" to PlatformVersions.CHECKSTYLE,
				"guava" to PlatformVersions.GUAVA,
				"jacoco" to PlatformVersions.JACOCO,
				"spotbugs" to PlatformVersions.SPOTBUGS,
				"pitestTool" to PlatformVersions.PITEST_TOOL,
				"pitestJunit5" to PlatformVersions.PITEST_JUNIT5,
				"junit" to PlatformVersions.JUNIT,
				"archunit" to PlatformVersions.ARCHUNIT,
				"errorprone" to PlatformVersions.ERROR_PRONE,
				"nullaway" to PlatformVersions.NULLAWAY,
			)
		generated.forEach { (catalogKey, value) ->
			assertEquals(canon(catalogKey), value, "PlatformVersions for $catalogKey must equal the catalog entry")
		}
	}

	@Test
	fun `the convention sources carry no version literal`() {
		val literal = Regex(""""\d+\.\d+(\.\d+)?(\.Final)?"|JavaLanguageVersion\.of\(\d+\)""")
		val allowed = setOf("\"0.00\"")
		conventions.forEach { (property, source) ->
			val found =
				literal
					.findAll(source)
					.map { it.value }
					.filterNot { it in allowed }
					.toList()
			assertTrue(found.isEmpty(), "${System.getProperty(property)} hard-codes $found; take the version from PlatformVersions")
		}
	}

	private fun canon(name: String): String =
		checkNotNull(System.getProperty("platform.canon.$name")) { "build-logic test task does not pass platform.canon.$name" }
}
