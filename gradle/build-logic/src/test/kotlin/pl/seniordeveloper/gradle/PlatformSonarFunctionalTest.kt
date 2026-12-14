package pl.seniordeveloper.gradle

import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.nio.file.Path

/** Opt-in analiza SonarQube: aktywowana wyłącznie z jawnym kluczem projektu. */
class PlatformSonarFunctionalTest {
	@TempDir
	lateinit var directory: Path

	@Test
	fun `sonar is not applied when no project key is configured`() {
		val consumer = ConsumerFixture(directory, "java-library")

		val result = consumer.runner("sonar", "--dry-run").buildAndFail()
		assertTrue(
			result.output.contains("Task 'sonar' not found"),
			"sonar task must not be registered without an explicit project key",
		)
	}

	@Test
	fun `explicit sonarProjectKey property enables root sonar task and coverage wiring`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript(INSPECT_SONAR)

		val plan = consumer.runner("sonar", "--dry-run", properties = mapOf("sonarProjectKey" to "DominikSienkiewicz_Explicit")).build().output
		assertTrue(plan.contains(":jacocoTestReport SKIPPED") && plan.contains(":sonar SKIPPED"), "sonar must follow the coverage report")
		val properties = consumer.runner("inspectSonar", properties = mapOf("sonarProjectKey" to "DominikSienkiewicz_Explicit")).build().output
		assertTrue(properties.contains("SONAR:sonar.projectKey=DominikSienkiewicz_Explicit"))
		assertTrue(properties.contains("jacocoTestReport.xml"))
	}

	@Test
	fun `platform sonar dsl projectKey enables sonar task`() {
		val consumer = ConsumerFixture(directory, "java-library")
		consumer.appendToBuildScript(
			"""
			platform {
			    sonar {
			        projectKey.set("DominikSienkiewicz_Dsl")
			    }
			}
			$INSPECT_SONAR
			""".trimIndent(),
		)

		val properties = consumer.runner("inspectSonar").build().output
		assertTrue(properties.contains("SONAR:sonar.projectKey=DominikSienkiewicz_Dsl"))
		assertFalse(properties.contains("fallback project key"))
	}

	private companion object {
		val INSPECT_SONAR =
			"""
			tasks.register("inspectSonar") {
			    val computed = tasks.named<org.sonarqube.gradle.SonarTask>("sonar").flatMap { it.properties }
			    doLast {
			        computed.get().filterKeys { it.endsWith("sonar.projectKey") || it.endsWith("xmlReportPaths") }
			            .forEach { (key, value) -> println("SONAR:${'$'}key=${'$'}value") }
			    }
			}
			""".trimIndent()
	}
}
