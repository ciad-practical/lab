#!/usr/bin/env bash
set -Eeuo pipefail
set -x

# Install prerequisites on Ubuntu/Debian if required.
if ! command -v apt-get >/dev/null 2>&1; then
    echo "This script supports Ubuntu/Debian. Install JDK 17+, Maven, curl and unzip manually."
    exit 1
fi
MISSING=()
command -v java >/dev/null 2>&1 || MISSING+=(openjdk-17-jdk)
command -v mvn >/dev/null 2>&1 || MISSING+=(maven)
command -v curl >/dev/null 2>&1 || MISSING+=(curl)
command -v unzip >/dev/null 2>&1 || MISSING+=(unzip)
command -v fuser >/dev/null 2>&1 || MISSING+=(psmisc)
if (( ${#MISSING[@]} )); then
    sudo apt-get update
    sudo apt-get install -y "${MISSING[@]}"
fi
for tool in java mvn curl unzip fuser; do
    command -v "$tool" >/dev/null 2>&1 || { echo "Missing: $tool"; exit 1; }
done

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$SCRIPT_DIR/exp5-monolithic"
mkdir -p "$WORK_DIR"

download_project() {
    local artifact="$1" package_name="$2" dependencies="$3" folder="$4"
    rm -rf "$folder"
    mkdir -p "$folder"
    curl -fsSL "https://start.spring.io/starter.zip?type=maven-project&language=java&groupId=com.example&artifactId=${artifact}&name=${artifact}&packageName=${package_name}&packaging=jar&javaVersion=17&dependencies=${dependencies}" -o "$WORK_DIR/${artifact}.zip"
    unzip -oq "$WORK_DIR/${artifact}.zip" -d "$folder"
    rm -f "$WORK_DIR/${artifact}.zip"
    [[ -f "$folder/pom.xml" ]] || { echo "pom.xml missing in $folder"; exit 1; }
}

start_app() {
    local folder="$1" port="$2" appname="$3" endpoint="$4"
    local pidfile="$WORK_DIR/${appname}.pid"
    local logfile="$WORK_DIR/${appname}.log"
    local jar

    # Stop an earlier lab process on this port so the browser cannot show stale output.
    fuser -k "${port}/tcp" >/dev/null 2>&1 || true
    sleep 2

    jar="$(find "$folder/target" -maxdepth 1 -type f -name '*.jar' ! -name '*-sources.jar' ! -name '*-javadoc.jar' | head -n 1)"
    [[ -n "$jar" ]] || { echo "JAR not found for $appname"; exit 1; }

    nohup java -jar "$jar" >"$logfile" 2>&1 </dev/null &
    echo $! > "$pidfile"
    echo "Starting $appname on port $port..."
    for attempt in $(seq 1 60); do
        if curl -fsS "http://localhost:${port}${endpoint}" >/dev/null 2>&1; then
            echo "$appname is responding at http://localhost:${port}${endpoint}"
            return 0
        fi
        if ! kill -0 "$(cat "$pidfile")" 2>/dev/null; then
            echo "$appname failed to start. Last log lines:"
            tail -n 50 "$logfile" || true
            exit 1
        fi
        sleep 2
    done

    echo "$appname did not respond at http://localhost:${port}${endpoint}."
    tail -n 50 "$logfile" || true
    exit 1
}

PROJECT="$WORK_DIR/shopping-monolith"
download_project "shopping-monolith" "com.example.shopping" "web" "$PROJECT"
mkdir -p "$PROJECT/src/main/java/com/example/shopping/controller" "$PROJECT/src/main/resources"

cat > "$PROJECT/src/main/java/com/example/shopping/controller/ProductController.java" <<'JAVA'
package com.example.shopping.controller;
import org.springframework.web.bind.annotation.*;
import java.util.List;
import java.util.Map;
@RestController
@RequestMapping("/products")
public class ProductController {
    @GetMapping
    public List<Map<String,Object>> products() {
        return List.of(
            Map.of("id",1,"name","Laptop","price",55000),
            Map.of("id",2,"name","Mouse","price",500),
            Map.of("id",3,"name","Keyboard","price",1200)
        );
    }
}
JAVA
cat > "$PROJECT/src/main/java/com/example/shopping/controller/OrderController.java" <<'JAVA'
package com.example.shopping.controller;
import org.springframework.web.bind.annotation.*;
import java.util.List;
import java.util.Map;
@RestController
@RequestMapping("/orders")
public class OrderController {
    @GetMapping
    public List<Map<String,Object>> orders() {
        return List.of(
            Map.of("orderId",101,"customer","Customer A","product","Laptop","amount",55000),
            Map.of("orderId",102,"customer","Customer B","product","Mouse","amount",500)
        );
    }
}
JAVA
cat > "$PROJECT/src/main/java/com/example/shopping/controller/CustomerController.java" <<'JAVA'
package com.example.shopping.controller;
import org.springframework.web.bind.annotation.*;
import java.util.List;
import java.util.Map;
@RestController
@RequestMapping("/customers")
public class CustomerController {
    @GetMapping
    public List<Map<String,Object>> customers() {
        return List.of(
            Map.of("id",1,"name","Customer A","email","customer.a@example.com"),
            Map.of("id",2,"name","Customer B","email","customer.b@example.com")
        );
    }
}
JAVA
echo "server.port=8080" > "$PROJECT/src/main/resources/application.properties"

(cd "$PROJECT" && mvn -q -DskipTests package)
start_app "$PROJECT" 8080 "monolithic" "/orders"

echo
echo "Monolithic application is running in the background."
echo "Products:  http://localhost:8080/products"
echo "Orders:    http://localhost:8080/orders"
echo "Customers: http://localhost:8080/customers"
echo "Log:       $WORK_DIR/monolithic.log"
echo "Stop:      kill \$(cat \"$WORK_DIR/monolithic.pid\")"
set +x
