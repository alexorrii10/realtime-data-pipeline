FROM maven:3.9-eclipse-temurin-21 AS jars
COPY pom.xml /b/pom.xml
RUN mvn -q -B -f /b/pom.xml dependency:copy-dependencies -DoutputDirectory=/jars -DincludeScope=runtime \
 && rm -f /jars/connect-*.jar /jars/kafka-clients-*.jar /jars/slf4j-reload4j-*.jar

FROM quay.io/debezium/connect:3.8.0.Final
COPY --from=jars --chown=kafka:kafka /jars /kafka/connect/iceberg
