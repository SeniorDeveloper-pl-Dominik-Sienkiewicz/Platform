package pl.seniordeveloper.gradle

import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.nio.file.Path

/** Profil BOM-u Spring Modulith: `platform.bom.springAi` (domyślnie true) wybiera platform-bom albo platform-core-bom. */
class PlatformBomProfileFunctionalTest {
	@TempDir
	lateinit var directory: Path

	@Test
	fun `Spring Modulith consumers keep Spring AI management by default`() {
		val consumer = ConsumerFixture(directory, "spring-app")
		selectProfile(consumer, null)
		val dependencies = runtimeDependencies(consumer)

		assertResolved(dependencies, springAiModel, "springAi")
	}

	@Test
	fun `the core profile leaves Spring AI unmanaged while keeping Spring Boot and security floors`() {
		val consumer = ConsumerFixture(directory, "spring-app")
		// Java Properties zostawia końcowe spacje w wartości, więc ten wiersz sprawdza też przycinanie.
		selectProfile(consumer, "platform.bom.springAi = false ")
		val dependencies = runtimeDependencies(consumer)

		assertTrue(dependencies.lineSequence().any { springAiModel in it && it.endsWith(" FAILED") }, dependencies)
		assertResolved(dependencies, "org.springframework.boot:spring-boot-starter", "springBoot")
		assertResolved(dependencies, "org.apache.tomcat.embed:tomcat-embed-core", "tomcat")
	}

	@Test
	fun `a profile value other than true or false fails with its gate code`() {
		val consumer = ConsumerFixture(directory, "spring-app")
		selectProfile(consumer, "platform.bom.springAi=TRUE")

		val result = consumer.runner("help").buildAndFail()
		assertTrue(
			result.output.contains("[PLAT-BOM-001] platform.bom.springAi must be true or false; got 'TRUE'"),
			result.output,
		)
	}

	/** Usuwa z gradle.properties startera każde ustawienie profilu i dopisuje [line], gdy jest. */
	private fun selectProfile(
		consumer: ConsumerFixture,
		line: String?,
	) {
		val properties = consumer.file("gradle.properties")
		val kept = properties.readLines().filterNot { it.startsWith("platformSpringAi") || it.startsWith("platform.bom.springAi") }
		properties.writeText((kept + listOfNotNull(line)).joinToString("\n", postfix = "\n"))
	}

	private fun runtimeDependencies(consumer: ConsumerFixture): String {
		consumer.appendToBuildScript("dependencies { implementation(\"$springAiModel\") }")
		return consumer.runner("dependencies", "--configuration", "runtimeClasspath").build().output
	}

	private fun assertResolved(
		dependencies: String,
		coordinate: String,
		versionKey: String,
	) {
		val version = System.getProperty("platform.canon.$versionKey")
		val resolved = Regex("""${Regex.escape(coordinate)}(?: -> |:)${Regex.escape(version)}(?:\s|$)""")
		assertTrue(dependencies.lineSequence().any { resolved.containsMatchIn(it) && !it.endsWith(" FAILED") }, dependencies)
	}

	private companion object {
		val springAiModel = "org.springframework.ai:spring-ai-model"
	}
}
