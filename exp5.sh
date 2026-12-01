#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="${1:-$PWD/exp5-lab}"
RUN_TEST="${2:-}"

command -v java >/dev/null 2>&1 || { echo "Missing java (JDK 17+)"; exit 1; }
command -v mvn >/dev/null 2>&1 || { echo "Missing mvn (Maven)"; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "Missing curl"; exit 1; }
command -v unzip >/dev/null 2>&1 || { echo "Missing unzip"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "Missing python3"; exit 1; }

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

fetch_starter() {
  local name="$1" pkg="$2" deps="$3" zip_file="$WORK_DIR/${name}.zip"
  rm -rf "$name" "$zip_file"
  curl -fsSL "https://start.spring.io/starter.zip?type=maven-project&language=java&baseDir=${name}&groupId=com.example&artifactId=${name}&name=${name}&packageName=${pkg}&packaging=jar&javaVersion=17&dependencies=${deps}" -o "$zip_file"
  unzip -oq "$zip_file" -d "$WORK_DIR"
  rm -f "$zip_file"
}

write_file() {
  local target="$1" content_b64="$2"
  python3 -c 'import base64, pathlib, sys; p = pathlib.Path(sys.argv[1]); p.parent.mkdir(parents=True, exist_ok=True); p.write_text(base64.b64decode(sys.argv[2]).decode("utf-8"))' "$target" "$content_b64"
}

# Monolith on 8080
fetch_starter "shopping-monolith" "com.example.shopping" "web,data-jpa,h2"

write_file "shopping-monolith/src/main/java/com/example/shopping/entity/Product.java" \
"cGFja2FnZSBjb20uZXhhbXBsZS5zaG9wcGluZy5lbnRpdHk7CmltcG9ydCBqYWthcnRhLnBlcnNpc3RlbmNlLiovCgpARW50aXR5CnB1YmxpYyBjbGFzcyBQcm9kdWN0IHsKICBASWQKICBwcml2YXRlIGludCBpZDsKICBwcml2YXRlIFN0cmluZyBuYW1lOwogIHByaXZhdGUgZG91YmxlIHByaWNlOwoKICBwdWJsaWMgUHJvZHVjdCgpIHt9CiAgcHVibGljIFByb2R1Y3QoaW50IGlkLCBTdHJpbmcgbmFtZSwgZG91YmxlIHByaWNlKSB7IHRoaXMuaWQgPSBpZDsgdGhpcy5uYW1lID0gbmFtZTsgdGhpcy5wcmljZSA9IHByaWNlOyB9CiAgcHVibGljIGludCBnZXRJZCgpIHsgcmV0dXJuIGlkOyB9CiAgcHVibGljIHZvaWQgc2V0SWQoaW50IGlkKSB7IHRoaXMuaWQgPSBpZDsgfQogIHB1YmxpYyBTdHJpbmcgZ2V0TmFtZSgpIHsgcmV0dXJuIG5hbWU7IH0KICBwdWJsaWMgdm9pZCBzZXROYW1lKFN0cmluZyBuYW1lKSB7IHRoaXMubmFtZSA9IG5hbWU7IH0KICBwdWJsaWMgZG91YmxlIGdldFByaWNlKCkgeyByZXR1cm4gcHJpY2U7IH0KICBwdWJsaWMgdm9pZCBzZXRQcmljZShkb3VibGUgcHJpY2UpIHsgdGhpcy5wcmljZSA9IHByaWNlOyB9Cn0K"

write_file "shopping-monolith/src/main/java/com/example/shopping/controller/ProductController.java" \
"cGFja2FnZSBjb20uZXhhbXBsZS5zaG9wcGluZy5jb250cm9sbGVyOwppbXBvcnQgY29tLmV4YW1wbGUuc2hvcHBpbmcuZW50aXR5LlByb2R1Y3Q7CmltcG9ydCBvcmcuc3ByaW5nZnJhbWV3b3JrLndlYi5iaW5kLmFubm90YXRpb24uKjsKaW1wb3J0IGphdmEudXRpbC4qOwoKQFJlc3RDb250cm9sbGVyCkBSZXF1ZXN0TWFwcGluZygiL3Byb2R1Y3RzIikKcHVibGljIGNsYXNzIFByb2R1Y3RDb250cm9sbGVyIHsKICBwcml2YXRlIGZpbmFsIExpc3Q8UHJvZHVjdD4gbGlzdCA9IG5ldSBBcnJheUxpc3Q8PigpOwogIEBHZXRNYXBwaW5nIHB1YmxpYyBMaXN0PFByb2R1Y3Q+IGdldFByb2R1Y3RzKCkgeyByZXR1cm4gbGlzdDsgfQogIEBQb3N0TWFwcGluZyBwdWJsaWMgU3RyaW5nIGFkZFByb2R1Y3QoQFJlcXVlc3RCb2R5IFByb2R1Y3QgcCkgeyBsaXN0LmFkZChwKTsgcmV0dXJuICJQcm9kdWN0IGFkZGVkIHN1Y2Nlc3NmdWxseSI7IH0KfQo="

write_file "shopping-monolith/src/main/java/com/example/shopping/controller/OrderController.java" \
"cGFja2FnZSBjb20uZXhhbXBsZS5zaG9wcGluZy5jb250cm9sbGVyOwppbXBvcnQgb3JnLnNwcmluZ2ZyYW1ld29yay53ZWIuYmluZC5hbm5vdGF0aW9uLio7CgpAUmVzdENvbnRyb2xsZXIKQFJlcXVlc3RNYXBwaW5nKCIvb3JkZXJzIikKcHVibGljIGNsYXNzIE9yZGVyQ29udHJvbGxlciB7CiAgQEdldE1hcHBpbmcgcHVibGljIFN0cmluZyBnZXRPcmRlcnMoKSB7IHJldHVybiAiT3JkZXIgZGV0YWlscyI7IH0KICBAUG9zdE1hcHBpbmcgcHVibGljIFN0cmluZyBjcmVhdGVPcmRlcigpIHsgcmV0dXJuICJPcmRlciBjcmVhdGVkIHN1Y2Nlc3NmdWxseSI7IH0KfQo="

write_file "shopping-monolith/src/main/java/com/example/shopping/controller/CustomerController.java" \
"cGFja2FnZSBjb20uZXhhbXBsZS5zaG9wcGluZy5jb250cm9sbGVyOwppbXBvcnQgb3JnLnNwcmluZ2ZyYW1ld29yay53ZWIuYmluZC5hbm5vdGF0aW9uLio7CgpAUmVzdENvbnRyb2xsZXIKQFJlcXVlc3RNYXBwaW5nKCIvY3VzdG9tZXJzIikKcHVibGljIGNsYXNzIEN1c3RvbWVyQ29udHJvbGxlciB7CiAgQEdldE1hcHBpbmcgcHVibGljIFN0cmluZyBnZXRDdXN0b21lcnMoKSB7IHJldHVybiAiQ3VzdG9tZXIgZGV0YWlscyI7IH0KICBAUG9zdE1hcHBpbmcgcHVibGljIFN0cmluZyBhZGRDdXN0b21lcigpIHsgcmV0dXJuICJDdXN0b21lciBhZGRlZCBzdWNjZXNzZnVsbHkiOyB9Cn0K"

write_file "shopping-monolith/src/main/resources/application.properties" \
"c2VydmVyLnBvcnQ9ODA4MApzcHJpbmcuZGF0YXNvdXJjZS51cmw9amRiYzpoMjptZW06c2hvcHBpbmdkYgpzcHJpbmcuZGF0YXNvdXJjZS51c2VybmFtZT1zYQpwc3ByaW5nLmRhdGFzb3VyY2UucGFzc3dvcmQ9CnNwcmluZy5qcGEuaGliZXJuYXRlLmRkbC1hdXRvPXVwZGF0ZQpzcHJpbmcuaDIuY29uc29sZS5lbmFibGVkPXRydWUK"

# Microservices on 8081, 8082, 8083
fetch_starter "product-service" "com.example.product" "web"
write_file "product-service/src/main/java/com/example/product/controller/ProductController.java" \
"cGFja2FnZSBjb20uZXhhbXBsZS5wcm9kdWN0LmNvbnRyb2xsZXI7CmltcG9ydCBvcmcuc3ByaW5nZnJhbWV3b3JrLndlYi5iaW5kLmFubm90YXRpb24uKjsKaW1wb3J0IGphdmEudXRpbC4qOwoKQFJlc3RDb250cm9sbGVyCkBSZXF1ZXN0TWFwcGluZygiL3Byb2R1Y3RzIikKcHVibGljIGNsYXNzIFByb2R1Y3RDb250cm9sbGVyIHsKICBQR2V0TWFwcGluZyBwdWJsaWMgTGlzdDxNYXA8U3RyaW5nLCBPYmplY3Q+PiBnZXRQcm9kdWN0cygpIHsKICAgIHJldHVybiBMaXN0Lm9mKE1hcC5vZigiaWQiLCAxLCAibmFtZSIsICJMYXB0b3AiLCAicHJpY2UiLCA1NTAwMCkpOwogIH0KfQo=" | sed 's/QR2V0TWFwcGluZw==/R0V0TWFwcGluZw==/'

# Write ProductController cleanly without base64 typo
python3 -c '
from pathlib import Path
Path("product-service/src/main/java/com/example/product/controller/ProductController.java").write_text("""package com.example.product.controller;

import org.springframework.web.bind.annotation.*;
import java.util.*;

@RestController
@RequestMapping("/products")
public class ProductController {
  @GetMapping
  public List> getProducts() {
    return List.of(Map.of("id", 1, "name", "Laptop", "price", 55000));
  }
}
""")
Path("product-service/src/main/resources/application.properties").write_text("server.port=8081\n")
'

fetch_starter "order-service" "com.example.order" "web"
python3 -c '
from pathlib import Path
Path("order-service/src/main/java/com/example/order/controller/OrderController.java").write_text("""package com.example.order.controller;

import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/orders")
public class OrderController {
  @GetMapping
  public String getOrders() {
    return "Order details";
  }
}
""")
Path("order-service/src/main/resources/application.properties").write_text("server.port=8082\n")
'

fetch_starter "customer-service" "com.example.customer" "web"
python3 -c '
from pathlib import Path
Path("customer-service/src/main/java/com/example/customer/controller/CustomerController.java").write_text("""package com.example.customer.controller;

import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/customers")
public class CustomerController {
  @GetMapping
  public String getCustomers() {
    return "Customer details";
  }
}
""")
Path("customer-service/src/main/resources/application.properties").write_text("server.port=8083\n")
'

for p in shopping-monolith product-service order-service customer-service; do
  (cd "$WORK_DIR/$p" && mvn -q -DskipTests package)
  echo "Built $p"
done

if [[ "$RUN_TEST" == "--test" ]]; then
  pids=()
  trap 'kill "${pids[@]}" 2>/dev/null || true' EXIT
  for p in shopping-monolith product-service order-service customer-service; do
    java -jar "$WORK_DIR/$p/target/"*.jar >/dev/null 2>&1 &
    pids+=($!)
  done
  sleep 10
  curl -sf -X POST http://localhost:8080/products -H "Content-Type: application/json" -d '{"id":1,"name":"Laptop","price":55000}' && echo
  curl -sf http://localhost:8080/products && echo
  curl -sf http://localhost:8080/orders && echo
  curl -sf http://localhost:8080/customers && echo
  curl -sf http://localhost:8081/products && echo
  curl -sf http://localhost:8082/orders && echo
  curl -sf http://localhost:8083/customers && echo
fi
