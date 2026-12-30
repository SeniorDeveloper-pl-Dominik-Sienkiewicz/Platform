# syntax=docker/dockerfile:1
FROM --platform=$BUILDPLATFORM eclipse-temurin:27-jdk AS builder
WORKDIR /build
# BEGIN verified migration classpath
ADD --checksum=sha256:34c9696e6fd4ebae87ba36e021fa491dfcb853c72e8dbe3e4177da22a1e9eacc --chmod=0444 https://repo.maven.apache.org/maven2/org/flywaydb/flyway-core/12.11.0/flyway-core-12.11.0.jar lib/
ADD --checksum=sha256:38836ae3d6851869e7235d5e2093c0eb4c45b97507b625de5cc38701f56a0439 --chmod=0444 https://repo.maven.apache.org/maven2/org/flywaydb/flyway-database-postgresql/12.11.0/flyway-database-postgresql-12.11.0.jar lib/
ADD --checksum=sha256:9776fca62dfc84f312d5c1aff9791f6f3cf56d518a8eca4a3a8dca7a95ef8881 --chmod=0444 https://repo.maven.apache.org/maven2/org/postgresql/postgresql/42.7.15/postgresql-42.7.15.jar lib/
ADD --checksum=sha256:c1afc3d8d6407af45b1c94d251f3f2f5fa5e84326be3e51f920bdad90e9be9b0 --chmod=0444 https://repo.maven.apache.org/maven2/tools/jackson/core/jackson-core/3.1.10/jackson-core-3.1.10.jar lib/
ADD --checksum=sha256:36b85bb4fbc5591650c5dca5870e91aeb842df18bac8dedfbeaf6993f1190a9a --chmod=0444 https://repo.maven.apache.org/maven2/tools/jackson/core/jackson-databind/3.1.10/jackson-databind-3.1.10.jar lib/
ADD --checksum=sha256:53ca085f4a150f703f49e1aabd935bd03b43e1ea3d55d135438292af22cef56b --chmod=0444 https://repo.maven.apache.org/maven2/com/fasterxml/jackson/core/jackson-annotations/2.21/jackson-annotations-2.21.jar lib/
# END verified migration classpath
COPY migrate/src/main/java/ src/
RUN --network=none javac -Xlint:all -Werror -cp 'lib/*' -d classes src/example/migrate/PostgresMigration.java

FROM eclipse-temurin:27-jre
WORKDIR /flyway
COPY --from=builder /build/lib/ lib/
COPY --from=builder /build/classes/ classes/
COPY --chmod=0444 migrate/schema schema
COPY --chmod=ugo=rX src/main/resources/db/migration/ sql/
USER 1001:1001
ENTRYPOINT ["java", "-cp", "classes:lib/*", "example.migrate.PostgresMigration"]
