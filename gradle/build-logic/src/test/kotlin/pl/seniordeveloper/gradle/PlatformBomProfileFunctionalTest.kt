package pl.seniordeveloper.gradle

import org.junit.jupiter.api.Assertions.assertFalse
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
		val managed = consumer.runner("dependencyManagement").build().output

		assertTrue(managed.contains("org.springframework.ai:spring-ai-model"), managed)
	}

	@Test
	fun `the core profile leaves Spring AI unmanaged while keeping Spring Boot and security floors`() {
		val managed = ConsumerFixture(directory, "spring-app").runner("dependencyManagement").build().output

		assertFalse(managed.contains("org.springframework.ai:spring-ai-model"), managed)
		assertTrue(managed.contains("org.springframework.boot:spring-boot-starter"), managed)
		assertTrue(managed.contains("org.apache.tomcat.embed:tomcat-embed-core"), managed)
	}
}
