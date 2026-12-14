package pl.seniordeveloper.platform.testing.arch.fixture.violating;

import org.springframework.context.annotation.Import;
import pl.seniordeveloper.platform.testing.PlatformSharedPostgresContainer;

@Import(PlatformSharedPostgresContainer.class)
public class UntaggedContainerTest {}
