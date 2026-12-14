// platform-bom (N-CAP-12, ADR-0013): kanał OGRANICZEŃ obok katalogu. Katalog trzyma aliasy i wersje, a BOM
// to, czego TOML nie wyrazi: importy BOM-ów, podłogi CVE i nadpisania zgodności z uzasadnieniem (because).
// Główny artefakt zachowuje profil Spring AI. Podprojekt publikuje ten sam BOM bez importu Spring AI.
// Każda wersja pochodzi z gradle/catalog; podłogę zdejmuje się razem z wpisem w katalogu.
plugins {
	`java-platform`
	`maven-publish`
}

allprojects {
	group = "pl.seniordeveloper"
	version = providers.gradleProperty("platformVersion").get()
	val legacyBom = this == rootProject

	pluginManager.withPlugin("java-platform") {
		javaPlatform {
			// Import innych platform (BOM-ów) to zależność, nie constraint.
			allowDependencies()
		}

		dependencies {
			// Jackson i OpenTelemetry przed Bootem: przy imporcie POM-u przez io.spring.dependency-management wygrywa pierwszy
			// zaimportowany BOM, a w Gradle najwyższa wersja — ta kolejność daje poprawioną wersję w obu modelach.
			api(platform("tools.jackson:jackson-bom:${libs.versions.jacksonBom.get()}")) {
				because("Security: enforce parser limits and validate deserialized types until Spring Boot manages Jackson 3.1.9 or later")
			}
			api(platform("com.fasterxml.jackson:jackson-bom:${libs.versions.jackson2Bom.get()}")) {
				because("Security: enforce parser limits and validate deserialized types until Spring Boot manages Jackson 2.21.9 or later")
			}
			api(platform("io.opentelemetry:opentelemetry-bom:${libs.versions.openTelemetry.get()}")) {
				because("CVE-2026-118259: align OpenTelemetry API and SDK until Spring Boot manages the patched release")
			}
			// JUnit przed Bootem: przy imporcie POM-u przez io.spring.dependency-management wygrywa pierwszy BOM.
			api(platform(libs.junit.bom))
			api(platform(libs.spring.boot.bom))
			api(platform(libs.spring.modulith.bom))
			if (legacyBom) api(platform(libs.spring.ai.bom))

			constraints {
				api("org.postgresql:postgresql:${libs.versions.postgresqlJdbc.get()}") {
					because("CVE-2026-134841 and related advisories: update the JDBC driver until Spring Boot manages the patched release")
				}
				listOf("logback-classic", "logback-core").forEach { artifact ->
					api("ch.qos.logback:$artifact:${libs.versions.logback.get()}") {
						because("CVE-2026-104721: align Logback modules at a release with the complete MDC discriminator fix")
					}
				}
				listOf("tomcat-embed-core", "tomcat-embed-el", "tomcat-embed-websocket").forEach { artifact ->
					api("org.apache.tomcat.embed:$artifact:${libs.versions.tomcat.get()}") {
						because("CVE: Tomcat 11.0.30 fixes CVE-2026-133325 (11.0.28-11.0.29); 11.0.29 fixed CVE-2026-116561, CVE-2026-116600 and related advisories affecting 11.0.27")
					}
				}
				// Boot Guavą nie zarządza: przynosi ją tranzytywnie Javers (biblioteka aplikacji spoza ramy, ADR-0037) i Error Prone,
				// więc podłoga jest constraintem.
				api("com.google.guava:guava:${libs.versions.guava.get()}") {
					because("CVE-2026-118042: prevent hash flooding when Javers or another dependency brings older Guava")
				}
				api("com.tngtech.archunit:archunit:${libs.versions.archunit.get()}") {
					because("compatibility: spring-modulith-core brings ArchUnit 1.4.2, which cannot read class-file 71 (Java 27)")
				}
				api(libs.archunit.junit5)
				api(libs.platform.test.fixtures)
				api(libs.platform.observability.starter)
				api(libs.platform.rate.limit.starter)
			}
		}
	}

	pluginManager.withPlugin("maven-publish") {
		val gprOwner = providers.gradleProperty("gpr.owner").orElse(providers.environmentVariable("GPR_OWNER")).getOrElse("seniordeveloper-pl-dominik-sienkiewicz")
		val gprRepo = providers.gradleProperty("gpr.repo").orElse(providers.environmentVariable("GPR_REPO")).getOrElse("Platform")

		publishing {
			publications {
				create<MavenPublication>("maven") { from(components["javaPlatform"]) }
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

		// Repozytorium testów TestKit w build-logic: spring-modulith-conventions importuje ten BOM, więc konsument
		// w TestKit musi go rozwiązać tak samo jak katalog.
		providers.gradleProperty("functionalTestRepository").orNull?.let { repository ->
			publishing.repositories.maven {
				name = "FunctionalTest"
				url = uri(repository)
			}
		}
	}
}

val coreBom = project(":platform-core-bom")
val legacyPom = layout.buildDirectory.file("publications/maven/pom-default.xml")
val corePom = coreBom.layout.buildDirectory.file("publications/maven/pom-default.xml")
val verifyBomProfiles = tasks.register<Exec>("verifyBomProfiles") {
	group = "verification"
	description = "Checks that the published BOM profiles differ only in Spring AI management."
	dependsOn(tasks.named("generatePomFileForMavenPublication"), ":platform-core-bom:generatePomFileForMavenPublication")
	val verifier = layout.projectDirectory.file("verify-bom-profiles.py")
	inputs.files(verifier, layout.projectDirectory.file("../../scripts/platform_xml.py"), legacyPom, corePom)
	commandLine("python3", verifier.asFile, legacyPom.get().asFile, corePom.get().asFile)
}

tasks.named("check") {
	dependsOn(verifyBomProfiles)
}
