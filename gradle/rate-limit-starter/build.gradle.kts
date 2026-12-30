plugins {
	`java-library`
	`maven-publish`
	id("seniordev.java-conventions")
	id("seniordev.quality-conventions")
}

group = "pl.seniordeveloper"
version = providers.gradleProperty("platformVersion").get()

java {
	// Sources i javadoc jar obok binarki: IDE konsumenta pokazuje źródła i przykłady z javadoc bez dekompilacji.
	withSourcesJar()
	withJavadocJar()
}

repositories { mavenCentral() }

// Ostrzeżenie Javadoc wywala `build` w ci.yml, więc wychodzi na PR-ze, nie dopiero przy publikacji javadocJar z taga.
tasks.javadoc { (options as CoreJavadocOptions).addBooleanOption("Werror", true) }

// Kod wydawany konsumentom: raport SpotBugs w każdym buildzie modułu, nie tylko co tydzień.
tasks.check { dependsOn("spotbugs") }

// quality-conventions jak u konsumenta (zasada 8); PIT tylko na pakietach modułu.
pitest {
	targetClasses.set(listOf("pl.seniordeveloper.platform.ratelimit.*"))
}

// Dependency locking — powtarzalne rozwiązywanie zależności (gradle.lockfile).
dependencyLocking {
	lockAllConfigurations()
}

dependencies {
	// Wspólne podłogi CVE bez dołączania profilu Spring AI do startera.
	api(platform(libs.platform.core.bom))
	// Auto-konfiguracja i SLF4J; aplikację webową (Spring MVC, servlet) wnosi konsument, więc tylko do kompilacji.
	api("org.springframework.boot:spring-boot-starter")
	compileOnly("org.springframework:spring-web")
	compileOnly("jakarta.servlet:jakarta.servlet-api")
	// Kubełki tokenów w pamięci; wersja z katalogu. Caffeine (wersja z BOM-u Boota) ogranicza liczbę kluczy.
	implementation(libs.bucket4j.core)
	implementation("com.github.ben-manes.caffeine:caffeine")
	// Konfiguracja annotationProcessor nie dziedziczy BOM-a z api — platforma osobno.
	annotationProcessor(platform(libs.platform.core.bom))
	annotationProcessor("org.springframework.boot:spring-boot-configuration-processor")

	testImplementation(platform(libs.platform.core.bom))
	testImplementation("net.jqwik:jqwik:${libs.versions.jqwikTest.get()}")
	testImplementation("org.springframework.boot:spring-boot-starter-test")
	testImplementation("org.springframework.boot:spring-boot-starter-webmvc")
	testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

tasks.test { systemProperty("jqwik.database", "build/jqwik-database") }

val gprOwner = providers.gradleProperty("gpr.owner").orElse(providers.environmentVariable("GPR_OWNER")).getOrElse("seniordeveloper-pl-dominik-sienkiewicz")
val gprRepo = providers.gradleProperty("gpr.repo").orElse(providers.environmentVariable("GPR_REPO")).getOrElse("Platform")

publishing {
	publications {
		create<MavenPublication>("maven") {
			from(components["java"])
		}
		withType<MavenPublication>().configureEach {
			pom {
				licenses {
					license {
						name.set("MIT License")
						url.set("https://github.com/SeniorDeveloper-pl-Dominik-Sienkiewicz/Platform/blob/main/LICENSE")
					}
				}
			}
		}
	}
	repositories {
		maven {
			name = "GitHubPackages"
			url = uri("https://maven.pkg.github.com/${gprOwner.lowercase()}/$gprRepo")
			credentials {
				username = providers.gradleProperty("gpr.user").orElse(providers.environmentVariable("GITHUB_ACTOR")).orNull
				password = providers.gradleProperty("gpr.key").orElse(providers.environmentVariable("GITHUB_TOKEN")).orNull
			}
		}
	}
}

// Repozytorium Maven bez poświadczeń dołączane do GitHub Release (scripts/release-assets.sh, N-SHOW-9).
providers.gradleProperty("platformBundleRepository").orNull?.let { repository ->
	publishing.repositories.maven {
		name = "Bundle"
		url = uri(repository)
	}
}

tasks.withType<Test>().configureEach { useJUnitPlatform() }
