package example.migrate;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.HashSet;
import java.util.Map;
import java.util.Objects;
import java.util.TreeSet;
import java.util.UUID;
import java.util.regex.Pattern;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.MigrationVersion;

public final class PostgresMigration {
  private static final Pattern SCHEMA = Pattern.compile("[a-z_][a-z0-9_]{0,62}");
  private static final Pattern DATABASE =
      Pattern.compile(
          "jdbc:postgresql://[a-zA-Z0-9.-]+(?::[0-9]{1,5})?/[a-zA-Z0-9_-]+"
              + "(?:\\?sslmode=(?:require|verify-ca|verify-full))?");
  private static final Pattern MIGRATION =
      Pattern.compile("(?:V([0-9]+(?:[._][0-9]+)*)|R)__(.+)\\.sql");
  private static final System.Logger LOG = System.getLogger(PostgresMigration.class.getName());

  private PostgresMigration() {}

  public static void main(String[] args) {
    var id = UUID.randomUUID();
    var start = Instant.now();
    try {
      int applied =
          migrate(
              Path.of("sql"),
              Files.readString(Path.of("schema")).strip(),
              databaseUrl(System.getenv("FLYWAY_URL")),
              required(System.getenv("FLYWAY_USER")),
              required(System.getenv("FLYWAY_PASSWORD")));
      LOG.log(
          System.Logger.Level.INFO,
          "operation=database.migrate id={0} outcome=success count={1} duration_ms={2}",
          id,
          applied,
          Duration.between(start, Instant.now()).toMillis());
    } catch (IOException | RuntimeException failure) {
      LOG.log(
          System.Logger.Level.ERROR,
          "operation=database.migrate id={0} outcome=failure type={1} duration_ms={2}",
          id,
          failure.getClass().getSimpleName(),
          Duration.between(start, Instant.now()).toMillis());
      System.exit(1);
    }
  }

  static int migrate(Path sql, String schema, String url, String user, String password)
      throws IOException {
    validate(schema, sql);
    var flyway =
        Flyway.configure()
            .loggers(new String[0])
            .locations("filesystem:" + sql.toAbsolutePath())
            .failOnMissingLocations(true)
            .schemas(schema)
            .defaultSchema(schema)
            .initSql("SET lock_timeout = '5s'")
            .lockRetryCount(5)
            .jdbcProperties(Map.of("connectTimeout", "10", "socketTimeout", "300"))
            .cleanDisabled(true)
            .baselineOnMigrate(false)
            .validateOnMigrate(true)
            .ignoreMigrationPatterns(new String[0])
            .validateMigrationNaming(true)
            .dataSource(url, user, password)
            .load();
    var result = flyway.migrate();
    if (!result.success) {
      throw new IllegalStateException("Flyway did not complete successfully");
    }
    flyway.validate();
    return result.migrationsExecuted;
  }

  static void validate(String schema, Path sql) throws IOException {
    if (schema == null
        || !SCHEMA.matcher(schema).matches()
        || schema.startsWith("pg_")
        || schema.equals("information_schema")) {
      throw new IllegalArgumentException("Expected one non-system PostgreSQL schema");
    }
    validateFiles(sql);
  }

  private static void validateFiles(Path sql) throws IOException {
    if (!Files.isDirectory(sql)) {
      throw new IllegalArgumentException("Missing SQL directory");
    }
    var versions = new TreeSet<MigrationVersion>();
    var repeatables = new HashSet<String>();
    try (var paths = Files.walk(sql)) {
      for (var file : paths.toList()) {
        if (Files.isSymbolicLink(file)) {
          throw new IllegalArgumentException("Links are not allowed in migrations");
        }
        if (Files.isDirectory(file)) {
          if (!file.equals(sql) && Files.isHidden(file)) {
            throw new IllegalArgumentException("Flyway skips hidden migration directories");
          }
          continue;
        }
        var name = MIGRATION.matcher(Objects.requireNonNull(file.getFileName()).toString());
        if (!Files.isRegularFile(file)
            || !Files.isReadable(file)
            || !name.matches()
            || Files.size(file) == 0) {
          throw new IllegalArgumentException("Expected a readable, non-empty V or R SQL migration");
        }
        boolean unique =
            name.group(1) == null
                ? repeatables.add(name.group(2).replace('_', ' '))
                : versions.add(MigrationVersion.fromVersion(name.group(1)));
        if (!unique) {
          throw new IllegalArgumentException("Duplicate Flyway migration");
        }
      }
    }
    if (versions.isEmpty() && repeatables.isEmpty()) {
      throw new IllegalArgumentException("Missing SQL migrations");
    }
  }

  static String required(String value) {
    if (value == null || value.isBlank()) {
      throw new IllegalArgumentException("Missing Flyway connection setting");
    }
    return value;
  }

  static String databaseUrl(String value) {
    if (!DATABASE.matcher(required(value)).matches()) {
      throw new IllegalArgumentException("Expected a PostgreSQL JDBC URL without credentials");
    }
    return value;
  }
}
