package pl.seniordeveloper.gradle

import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.nio.file.Path

class PlatformBomProfileFunctionalTest {
	@TempDir
	lateinit var directory: Path

	@Test
	fun `Spring Modulith consumers keep Spring AI management by default`() {
		val consumer = ConsumerFixture(directory, "spring-app")
		val properties = consumer.file("gradle.properties")
		properties.writeText(
			properties.readLines().filterNot { it.startsWith("platformSpringAi=") }.joinToString("\n", postfix = "\n"),
		)
		val dependencies = runtimeDependencies(consumer)

		assertResolved(dependencies, springAiModel, "springAi")
	}

	@Test
	fun `the core profile leaves Spring AI unmanaged while keeping Spring Boot and security floors`() {
		val dependencies = runtimeDependencies(ConsumerFixture(directory, "spring-app"))

		assertTrue(dependencies.lineSequence().any { springAiModel in it && it.endsWith(" FAILED") }, dependencies)
		assertResolved(dependencies, "org.springframework.boot:spring-boot-starter", "springBoot")
		assertResolved(dependencies, "org.apache.tomcat.embed:tomcat-embed-core", "tomcat")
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
