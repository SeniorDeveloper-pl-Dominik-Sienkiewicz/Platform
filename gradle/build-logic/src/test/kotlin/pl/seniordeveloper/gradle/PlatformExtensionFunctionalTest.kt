package pl.seniordeveloper.gradle

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.nio.file.Path

/** Typowany blok `platform { }` (N-DX-15): wygrywa z właściwościami, a bez niego działają jak dotąd. */
class PlatformExtensionFunctionalTest {
	@TempDir
	lateinit var directory: Path

	@Test
	fun `the platform block sets the effective coverage threshold`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript("platform {\n    coverage { minimum.set(\"0.5\".toBigDecimal()) }\n}")

		val result = consumer.runner("jacocoTestCoverageVerification", properties = mapOf("coverageMinimum" to "0.99")).build()
		assertTrue(
			result.output.contains("Coverage gate: minimum=0.5 (source: platform.coverage.minimum)"),
			"the platform block must win over coverageMinimum and say so",
		)
	}

	@Test
	fun `a threshold outside 0 to 1 names the platform block`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript("platform {\n    coverage { minimum.set(\"80\".toBigDecimal()) }\n}")

		val result = consumer.runner("jacocoTestCoverageVerification").buildAndFail()
		assertTrue(result.output.contains("[PLAT-COV-002] platform.coverage.minimum must be a decimal between 0 and 1"))
	}

	@Test
	fun `mutation targets and static analysis map onto PIT and SpotBugs`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript(
			"""
			platform {
			    mutation { targetPackages.add("example.library") }
			    staticAnalysis { failOnBugs.set(true) }
			}
			tasks.register("inspectPlatform") {
			    val targets = pitest.targetClasses
			    val ignore = spotbugs.ignoreFailures
			    doLast { println("PLATFORM:${'$'}{targets.get()}:${'$'}{ignore.get()}") }
			}
			""".trimIndent(),
		)
		val result = consumer.runner("inspectPlatform").build()
		assertEquals("PLATFORM:[example.library.*]:false", result.output.lineSequence().single { it.startsWith("PLATFORM:") })
	}

	@Test
	fun `without the block the defaults stay`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript(
			"""
			tasks.register("inspectPlatform") {
			    val targets = pitest.targetClasses.map { it.toString() }.orElse("unset")
			    val ignore = spotbugs.ignoreFailures
			    doLast { println("PLATFORM:${'$'}{targets.get()}:${'$'}{ignore.get()}") }
			}
			""".trimIndent(),
		)
		val result = consumer.runner("inspectPlatform", "jacocoTestCoverageVerification", properties = mapOf("coverageMinimum" to "0.10")).build()
		assertEquals("PLATFORM:unset:true", result.output.lineSequence().single { it.startsWith("PLATFORM:") })
		assertTrue(result.output.contains("Coverage gate: minimum=0.10 (source: coverageMinimum)"))
	}

	@Test
	fun `report-only SpotBugs stays out of check and runs through its own task`() {
		val consumer = ConsumerFixture(directory, "java-library")

		val check = consumer.runner("check", "--dry-run").build().output
		assertFalse(check.contains(":spotbugs"), "a report nobody is stopped by must not slow every build:\n$check")
		assertTrue(check.contains(":checkstyleMain"), "the other gates must stay on check:\n$check")

		val report = consumer.runner("spotbugs", "--dry-run").build().output
		assertTrue(report.contains(":spotbugsMain") && report.contains(":spotbugsTest"), report)
	}

	@Test
	fun `SpotBugs that fails the build stays on check`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript("platform {\n    staticAnalysis { failOnBugs.set(true) }\n}")

		val check = consumer.runner("check", "--dry-run").build().output
		assertTrue(check.contains(":spotbugsMain") && check.contains(":spotbugsTest"), check)
	}

	@Test
	fun `a single blocking SpotBugs task stays on check`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript(
			"tasks.named<com.github.spotbugs.snom.SpotBugsTask>(\"spotbugsMain\") { ignoreFailures = false }",
		)

		val check = consumer.runner("check", "--dry-run").build().output
		assertTrue(check.contains(":spotbugsMain"), check)
		assertFalse(check.contains(":spotbugsTest"), check)
	}

	@Test
	fun `report-only SpotBugs writes the XML reports that spotbugs_yml collects`() {
		val consumer = ConsumerFixture(directory, "java-library")

		consumer.runner("spotbugs").build()

		listOf("main", "test").forEach { sourceSet ->
			val report = consumer.file("build/reports/spotbugs/$sourceSet.xml")
			assertTrue(report.isFile && report.readText().contains("<BugCollection"), "missing SpotBugs report $report")
		}
	}

	@Test
	fun `SpotBugs that fails the build prints its findings`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript("platform {\n    staticAnalysis { failOnBugs.set(true) }\n}")
		consumer.file("src/main/java/example/library/Leaky.java").writeText(
			"""
			package example.library;

			public final class Leaky {
			  private final int[] values = {1};

			  public int[] values() {
			    return values;
			  }
			}
			""".trimIndent() + "\n",
		)

		val result = consumer.runner("spotbugsMain").buildAndFail()
		assertTrue(result.output.contains("EI: example.library.Leaky.values()"), result.output)
	}
}
