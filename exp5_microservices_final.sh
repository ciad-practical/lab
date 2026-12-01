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
WORK_DIR="$SCRIPT_DIR/exp5-microservices"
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

PRODUCT="$WORK_DIR/product-service"
ORDER="$WORK_DIR/order-service"
CUSTOMER="$WORK_DIR/customer-service"

download_project "product-service" "com.example.product" "web" "$PRODUCT"
download_project "order-service" "com.example.order" "web" "$ORDER"
download_project "customer-service" "com.example.customer" "web" "$CUSTOMER"

mkdir -p "$PRODUCT/src/main/java/com/example/product/controller" "$PRODUCT/src/main/resources"
cat > "$PRODUCT/src/main/java/com/example/product/controller/ProductController.java" <<'JAVA'
package com.example.product.controller;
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
echo "server.port=8081" > "$PRODUCT/src/main/resources/application.properties"

mkdir -p "$ORDER/src/main/java/com/example/order/controller" "$ORDER/src/main/resources"
cat > "$ORDER/src/main/java/com/example/order/controller/OrderController.java" <<'JAVA'
package com.example.order.controller;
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
echo "server.port=8082" > "$ORDER/src/main/resources/application.properties"

mkdir -p "$CUSTOMER/src/main/java/com/example/customer/controller" "$CUSTOMER/src/main/resources"
cat > "$CUSTOMER/src/main/java/com/example/customer/controller/CustomerController.java" <<'JAVA'
package com.example.customer.controller;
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
echo "server.port=8083" > "$CUSTOMER/src/main/resources/application.properties"

for project in "$PRODUCT" "$ORDER" "$CUSTOMER"; do
    (cd "$project" && mvn -q -DskipTests package)
done

# One script invocation starts all three services in the background.
start_app "$PRODUCT" 8081 "product-service" "/products"
start_app "$ORDER" 8082 "order-service" "/orders"
start_app "$CUSTOMER" 8083 "customer-service" "/customers"

echo
echo "All three microservices are running in the background."
echo "Product:   http://localhost:8081/products"
echo "Orders:    http://localhost:8082/orders"
echo "Customers: http://localhost:8083/customers"
echo "Logs/PIDs: $WORK_DIR/"
echo "Stop all:  for f in \"$WORK_DIR\"/*.pid; do kill \"\$(cat \"\$f\")\" 2>/dev/null || true; done"
set +x
