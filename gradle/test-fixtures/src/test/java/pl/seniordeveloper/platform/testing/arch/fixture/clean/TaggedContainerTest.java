package pl.seniordeveloper.platform.testing.arch.fixture.clean;

import org.springframework.context.annotation.Import;
import pl.seniordeveloper.platform.testing.IntegrationTest;
import pl.seniordeveloper.platform.testing.PlatformSharedPostgresContainer;

@IntegrationTest
@Import(PlatformSharedPostgresContainer.class)
public class TaggedContainerTest {}
