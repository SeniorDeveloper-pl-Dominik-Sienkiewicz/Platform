plugins {
	application
	id("seniordev.java-conventions")
}

application { mainClass.set("example.migrate.PostgresMigration") }

dependencies {
	implementation(platform(libs.platform.core.bom))
	implementation("org.flywaydb:flyway-core")
	runtimeOnly("org.flywaydb:flyway-database-postgresql")
	runtimeOnly("org.postgresql:postgresql")

	testImplementation(libs.platform.test.fixtures)
	testImplementation("org.assertj:assertj-core")
}

tasks.test { useJUnitPlatform { excludeTags("integration") } }

val integrationTest = tasks.register<Test>("integrationTest") {
	description = "Runs the previous backend contract before and after the migration on a fresh PostgreSQL container."
	group = "verification"
	testClassesDirs = sourceSets.test.get().output.classesDirs
	classpath = sourceSets.test.get().runtimeClasspath
	useJUnitPlatform { includeTags("integration") }
	inputs.dir(layout.projectDirectory.dir("previous"))
	inputs.dir(layout.projectDirectory.dir("../src/main/resources/db/migration"))
	inputs.file(layout.projectDirectory.file("schema"))
	inputs.file(layout.projectDirectory.file("src/test/java/example/migrate/PreviousBackendIT.java"))
	filter {
		includeTestsMatching("example.migrate.PreviousBackendIT.previousBackendRemainsCompatible")
		isFailOnNoMatchingTests = true
	}
	shouldRunAfter(tasks.test)
}

tasks.check { dependsOn(integrationTest) }
