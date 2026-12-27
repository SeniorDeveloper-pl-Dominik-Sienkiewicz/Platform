package pl.seniordeveloper.gradle

import com.puppycrawl.tools.checkstyle.api.AuditEvent
import com.puppycrawl.tools.checkstyle.api.Configuration
import com.puppycrawl.tools.checkstyle.api.SeverityLevel
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File

/**
 * Guard zgodności platform-checkstyle z google-java-format (Spotless).
 *
 * Spotless w seniordev.java-conventions formatuje kod przez googleJavaFormat(), a Checkstyle
 * weryfikuje TEN SAM kod. Każda konstrukcja, którą google-java-format wymusza, MUSI przechodzić
 * przez checkstyle.xml — inaczej konsument wpada w ping-pong: spotlessApply psuje checkstyle
 * i odwrotnie, bez żadnego formatowania spełniającego oba narzędzia.
 */
class PlatformCheckstyleConfigTest {
	@TempDir
	lateinit var tempDir: File

	@Test
	fun `pusta lambda w formacie google-java-format przechodzi checkstyle`() {
		// google-java-format renderuje pustą lambdę jako `() -> {}` (bez spacji w klamrach).
		val fixture = File(tempDir, "EmptyLambdaFixture.java")
		fixture.writeText(
			"""
			package pl.seniordeveloper.gradle.fixture;

			class EmptyLambdaFixture {
			  private final Runnable noop = () -> {};
			}
			""".trimIndent() + "\n",
		)

		val violations = CheckstyleAudit.violations(tempDir, listOf(fixture))

		assertTrue(
			violations.isEmpty(),
			"checkstyle.xml odrzuca kod w formacie google-java-format:\n" + CheckstyleAudit.describe(violations),
		)
	}

	@Test
	fun `a method above a size limit is a warning and a method at the limit passes`() {
		assertEquals(emptyList<String>(), findings(method(statements = 58)), "60 lines, signature and closing brace included")
		assertEquals(listOf("warning MethodLengthCheck"), findings(method(statements = 59)))
		assertEquals(emptyList<String>(), findings(method(branches = 14)), "complexity 15")
		assertEquals(listOf("warning CyclomaticComplexityCheck"), findings(method(branches = 15)))
		assertEquals(emptyList<String>(), findings(method(parameters = 7)))
		assertEquals(listOf("warning ParameterNumberCheck"), findings(method(parameters = 8)))
	}

	@Test
	fun `blank lines, one flat switch, constructors and overrides are not size findings`() {
		val blankLines = "  void run() {\n" + "    step();\n\n".repeat(40) + "  }\n\n  void step() {}\n"
		val cases = (1..20).joinToString("") { "      case $it -> \"$it\";\n" }
		val flatSwitch = "  String name(int code) {\n    return switch (code) {\n$cases      default -> \"other\";\n    };\n  }\n"
		val constructor = "  SizeFixture(${parameters(12)}) {}\n"
		val override = "  @Override\n  public void run(${parameters(8)}) {}\n"

		listOf(blankLines, flatSwitch, constructor, override).forEach { body ->
			assertEquals(emptyList<String>(), findings(body), body)
		}
	}

	@Test
	fun `only the size rules are warnings, because the build ignores warnings`() {
		val root = CheckstyleAudit.configuration(tempDir)

		assertEquals("error", severity(root, "unset"))
		assertEquals(
			setOf("MethodLength", "CyclomaticComplexity", "ParameterNumber"),
			effectiveSeverities(root, "error").filter { it.second != "error" }.map { it.first }.toSet(),
			"every other rule must keep severity error: seniordev.java-conventions gates on maxErrors only",
		)
	}

	@Test
	fun `an existing rule still reports an error`() {
		assertEquals(listOf("error NeedBracesCheck"), findings("  int size(int n) {\n    if (n > 0) return n;\n    return 0;\n  }\n"))
	}

	private fun method(
		statements: Int = 0,
		branches: Int = 0,
		parameters: Int = 0,
	): String =
		"  void run(${parameters(parameters)}) {\n" +
			"    step();\n".repeat(statements) +
			"    if (ready()) {\n      step();\n    }\n".repeat(branches) +
			"  }\n\n  void step() {}\n\n  boolean ready() {\n    return true;\n  }\n"

	private fun parameters(count: Int): String = (1..count).joinToString(", ") { "int p$it" }

	private fun findings(body: String): List<String> {
		val fixture = File(tempDir, "SizeFixture.java")
		fixture.writeText("package pl.seniordeveloper.gradle.fixture;\n\nclass SizeFixture {\n$body}\n")
		return CheckstyleAudit.violations(tempDir, listOf(fixture)).map { "${it.severity()} ${it.sourceName.substringAfterLast('.')}" }
	}

	private fun AuditEvent.severity(): String = (severityLevel ?: SeverityLevel.ERROR).getName()

	private fun effectiveSeverities(
		module: Configuration,
		inherited: String,
	): List<Pair<String, String>> =
		module.children.flatMap { child ->
			val own = severity(child, inherited)
			listOf(child.name to own) + effectiveSeverities(child, own)
		}

	private fun severity(
		module: Configuration,
		inherited: String,
	): String = if ("severity" in module.propertyNames) module.getProperty("severity") else inherited
}
