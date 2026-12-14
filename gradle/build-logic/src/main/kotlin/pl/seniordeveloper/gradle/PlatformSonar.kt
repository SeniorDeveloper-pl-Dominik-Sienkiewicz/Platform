package pl.seniordeveloper.gradle

import org.gradle.api.Project
import org.sonarqube.gradle.SonarExtension

/**
 * Ustawienia całej analizy SonarQube Cloud w korzeniu hierarchii (F-13, zasada 8): host, organizacja i projectKey
 * raz, w projekcie root, który zaaplikował org.sonarqube (opt-in przez `platform { sonar { projectKey } }` lub `-PsonarProjectKey=...`),
 * a `sonar` czeka na raport JaCoCo każdego projektu. Woła je `seniordev.quality-conventions`.
 */
object PlatformSonar {
	private const val CONFIGURED = "platformSonarConfigured"

	fun configureAnalysis(
		project: Project,
		projectKey: String,
	) {
		val extra = project.extensions.extraProperties
		if (extra.has(CONFIGURED)) return
		extra.set(CONFIGURED, true)
		project.extensions.configure(SonarExtension::class.java) {
			properties {
				property("sonar.host.url", "https://sonarcloud.io")
				property("sonar.organization", "dominiksienkiewicz")
				property("sonar.projectKey", projectKey)
			}
		}
		// `sonar` czyta ŚWIEŻE raporty pokrycia (JaCoCo z java-conventions) wszystkich projektów; nazwy tasków
		// rozwiązuje dopiero graf, gdy każdy projekt jest już skonfigurowany.
		project.tasks.named("sonar") {
			dependsOn(project.provider { project.allprojects.mapNotNull { it.tasks.findByName("jacocoTestReport") } })
		}
	}
}
