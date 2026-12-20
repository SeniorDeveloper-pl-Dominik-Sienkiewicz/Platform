package pl.seniordeveloper.platform.testing.arch;

import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;

import com.tngtech.archunit.lang.ArchRule;
import java.util.List;

/**
 * Preset architektury heksagonalnej (porty i adaptery), uogólniony z reguł Azimutha: domena nie zna
 * frameworków ani pozostałych warstw, a aplikacja nie zna adapterów — rozmawia z nimi przez porty.
 * Gotowy zestaw z regułami Platform i kanonem pakietów daje {@link AbstractArchitectureTest}.
 *
 * <pre>{@code
 * @ArchTest
 * void hexagonal(JavaClasses classes) {
 *   HexagonalRules.of("..domain..", "..application..", "..adapter..").forEach(rule -> rule.check(classes));
 * }
 * }</pre>
 */
public final class HexagonalRules {

  private HexagonalRules() {}

  /**
   * Reguły dla trzech warstw, podanych jako wzorce pakietów ArchUnit.
   *
   * @param domain pakiety domeny, np. {@code ..domain..}
   * @param application pakiety warstwy aplikacji (porty i przypadki użycia), np. {@code
   *     ..application..}
   * @param adapter pakiety adapterów, np. {@code ..adapter..}
   * @return reguły w kolejności: domena bez frameworków, domena bez warstw zewnętrznych, aplikacja
   *     bez adapterów
   */
  public static List<ArchRule> of(String domain, String application, String adapter) {
    return List.of(
        domainIsFreeOfFrameworks(domain),
        domainDependsOnNothingOutsideItself(domain, application, adapter),
        applicationReachesAdaptersThroughPorts(application, adapter));
  }

  /**
   * Adapter wyjściowy (np. {@code adapter.out}) implementuje port i nie woła adaptera wejściowego
   * (np. {@code adapter.in}); poza {@link #of(String, String, String)}, żeby ta lista zachowała
   * swoje trzy reguły.
   *
   * @param outboundAdapter pakiety adapterów wyjściowych, np. {@code ..adapter.out..}
   * @param inboundAdapter pakiety adapterów wejściowych, np. {@code ..adapter.in..}
   * @return reguła: adaptery wyjściowe nie zależą od wejściowych
   */
  public static ArchRule outboundAdaptersDoNotDependOnInboundAdapters(
      String outboundAdapter, String inboundAdapter) {
    return noClasses()
        .that()
        .resideInAPackage(outboundAdapter)
        .should()
        .dependOnClassesThat()
        .resideInAPackage(inboundAdapter)
        .because("an outbound adapter never calls an inbound adapter");
  }

  /**
   * Sprawdza, czy podane pakiety domeny są wolne od frameworków.
   *
   * @param domain wzorzec pakietów domeny w składni ArchUnit
   * @return reguła zabraniająca zależności domeny od Springa, Jakarta Persistence i Jakarta Servlet
   */
  public static ArchRule domainIsFreeOfFrameworks(String domain) {
    return noClasses()
        .that()
        .resideInAPackage(domain)
        .should()
        .dependOnClassesThat()
        .resideInAnyPackage("org.springframework..", "jakarta.persistence..", "jakarta.servlet..")
        .because("the domain stays free of frameworks");
  }

  /**
   * Sprawdza, czy domena nie zależy od aplikacji ani od adapterów.
   *
   * @param domain wzorzec pakietów domeny w składni ArchUnit
   * @param application wzorzec pakietów aplikacji w składni ArchUnit
   * @param adapter wzorzec pakietów adapterów w składni ArchUnit
   * @return reguła zabraniająca zależności domeny od wskazanych pakietów aplikacji i adapterów
   */
  public static ArchRule domainDependsOnNothingOutsideItself(
      String domain, String application, String adapter) {
    return noClasses()
        .that()
        .resideInAPackage(domain)
        .should()
        .dependOnClassesThat()
        .resideInAnyPackage(application, adapter)
        .because("the domain depends on nothing outside itself");
  }

  /**
   * Sprawdza, czy aplikacja nie zależy bezpośrednio od adapterów.
   *
   * @param application wzorzec pakietów aplikacji w składni ArchUnit
   * @param adapter wzorzec pakietów adapterów w składni ArchUnit
   * @return reguła zabraniająca zależności aplikacji od wskazanych pakietów adapterów
   */
  public static ArchRule applicationReachesAdaptersThroughPorts(
      String application, String adapter) {
    return noClasses()
        .that()
        .resideInAPackage(application)
        .should()
        .dependOnClassesThat()
        .resideInAPackage(adapter)
        .because("the application reaches adapters only through its ports");
  }

  /**
   * Sprawdza, czy adapter wejściowy nie omija portów aplikacji.
   *
   * @param inboundAdapter wzorzec pakietów adapterów wejściowych
   * @param outboundAdapter wzorzec pakietów adapterów wyjściowych
   * @return reguła blokująca bezpośrednią zależność między adapterami
   */
  public static ArchRule inboundAdaptersDoNotDependOnOutboundAdapters(
      String inboundAdapter, String outboundAdapter) {
    return noClasses()
        .that()
        .resideInAPackage(inboundAdapter)
        .should()
        .dependOnClassesThat()
        .resideInAPackage(outboundAdapter)
        .because("an inbound adapter reaches persistence through the application");
  }
}
