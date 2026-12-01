#!/usr/bin/env bash
# Experiment 6: Develop and test RESTful APIs for microservices using Spring Boot.
# Creates a standalone CRUD Product REST API with Spring Data JPA and H2.
# Run: chmod +x exp6.sh && bash -x exp6.sh

set -Eeuo pipefail
set -x

# Install required packages on Ubuntu/Debian if missing.
if ! command -v apt-get >/dev/null 2>&1; then
    echo "This automatic installer supports Ubuntu/Debian. Install JDK 17+, Maven, curl and unzip manually."
    exit 1
fi

MISSING=()
command -v java >/dev/null 2>&1 || MISSING+=(openjdk-17-jdk)
command -v mvn >/dev/null 2>&1 || MISSING+=(maven)
command -v curl >/dev/null 2>&1 || MISSING+=(curl)
command -v unzip >/dev/null 2>&1 || MISSING+=(unzip)

if (( ${#MISSING[@]} > 0 )); then
    sudo apt-get update
    sudo apt-get install -y "${MISSING[@]}"
fi

for tool in java mvn curl unzip; do
    command -v "$tool" >/dev/null 2>&1 || { echo "Missing required command: $tool"; exit 1; }
done

java -version
mvn -version

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$SCRIPT_DIR/exp6-rest-api"
PROJECT="$WORK_DIR/product-service"
PORT=8080
PID_FILE="$WORK_DIR/product-service.pid"
LOG_FILE="$WORK_DIR/product-service.log"

# Stop an earlier copy of this experiment on port 8080, if present.
if command -v fuser >/dev/null 2>&1; then
    fuser -k "${PORT}/tcp" >/dev/null 2>&1 || true
else
    sudo apt-get update
    sudo apt-get install -y psmisc
    fuser -k "${PORT}/tcp" >/dev/null 2>&1 || true
fi
sleep 2

# Recreate only this experiment's own output directory.
rm -rf "$WORK_DIR"
mkdir -p "$PROJECT"

# Generate Spring Boot Maven project. Spring Initializr selects its current compatible default.
curl -fsSL "https://start.spring.io/starter.zip?type=maven-project&language=java&groupId=com.example&artifactId=product-service&name=product-service&packageName=com.example.productservice&packaging=jar&javaVersion=17&dependencies=web,data-jpa,h2" -o "$WORK_DIR/project.zip"
unzip -oq "$WORK_DIR/project.zip" -d "$PROJECT"
rm -f "$WORK_DIR/project.zip"

[[ -f "$PROJECT/pom.xml" ]] || { echo "ERROR: pom.xml was not downloaded."; exit 1; }

mkdir -p \
  "$PROJECT/src/main/java/com/example/productservice/model" \
  "$PROJECT/src/main/java/com/example/productservice/repository" \
  "$PROJECT/src/main/java/com/example/productservice/service" \
  "$PROJECT/src/main/java/com/example/productservice/controller" \
  "$PROJECT/src/main/java/com/example/productservice/config" \
  "$PROJECT/src/main/resources"

# Entity layer
cat > "$PROJECT/src/main/java/com/example/productservice/model/Product.java" <<'JAVA'
package com.example.productservice.model;

import jakarta.persistence.*;

@Entity
@Table(name = "products")
public class Product {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private String name;

    private String description;

    @Column(nullable = false)
    private Double price;

    public Product() {}

    public Product(String name, String description, Double price) {
        this.name = name;
        this.description = description;
        this.price = price;
    }

    public Long getId() { return id; }
    public void setId(Long id) { this.id = id; }
    public String getName() { return name; }
    public void setName(String name) { this.name = name; }
    public String getDescription() { return description; }
    public void setDescription(String description) { this.description = description; }
    public Double getPrice() { return price; }
    public void setPrice(Double price) { this.price = price; }
}
JAVA

# Repository layer
cat > "$PROJECT/src/main/java/com/example/productservice/repository/ProductRepository.java" <<'JAVA'
package com.example.productservice.repository;

import com.example.productservice.model.Product;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

@Repository
public interface ProductRepository extends JpaRepository<Product, Long> {
}
JAVA

# Business/service layer
cat > "$PROJECT/src/main/java/com/example/productservice/service/ProductService.java" <<'JAVA'
package com.example.productservice.service;

import com.example.productservice.model.Product;
import com.example.productservice.repository.ProductRepository;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.Optional;

@Service
public class ProductService {
    private final ProductRepository repository;

    public ProductService(ProductRepository repository) {
        this.repository = repository;
    }

    public Product createProduct(Product product) {
        return repository.save(product);
    }

    public List<Product> getAllProducts() {
        return repository.findAll();
    }

    public Optional<Product> getProductById(Long id) {
        return repository.findById(id);
    }

    public Optional<Product> updateProduct(Long id, Product details) {
        return repository.findById(id).map(existing -> {
            existing.setName(details.getName());
            existing.setDescription(details.getDescription());
            existing.setPrice(details.getPrice());
            return repository.save(existing);
        });
    }

    public boolean deleteProduct(Long id) {
        if (!repository.existsById(id)) {
            return false;
        }
        repository.deleteById(id);
        return true;
    }
}
JAVA

# REST controller with CRUD endpoints
cat > "$PROJECT/src/main/java/com/example/productservice/controller/ProductController.java" <<'JAVA'
package com.example.productservice.controller;

import com.example.productservice.model.Product;
import com.example.productservice.service.ProductService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/products")
public class ProductController {
    private final ProductService service;

    public ProductController(ProductService service) {
        this.service = service;
    }

    @PostMapping
    public ResponseEntity<Product> createProduct(@RequestBody Product product) {
        return new ResponseEntity<>(service.createProduct(product), HttpStatus.CREATED);
    }

    @GetMapping
    public ResponseEntity<List<Product>> getAllProducts() {
        return ResponseEntity.ok(service.getAllProducts());
    }

    @GetMapping("/{id}")
    public ResponseEntity<Product> getProductById(@PathVariable Long id) {
        return service.getProductById(id)
                .map(ResponseEntity::ok)
                .orElse(ResponseEntity.notFound().build());
    }

    @PutMapping("/{id}")
    public ResponseEntity<Product> updateProduct(
            @PathVariable Long id, @RequestBody Product product) {
        return service.updateProduct(id, product)
                .map(ResponseEntity::ok)
                .orElse(ResponseEntity.notFound().build());
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> deleteProduct(@PathVariable Long id) {
        return service.deleteProduct(id)
                ? ResponseEntity.noContent().build()
                : ResponseEntity.notFound().build();
    }
}
JAVA

# Seed sample products so GET returns useful data immediately.
cat > "$PROJECT/src/main/java/com/example/productservice/config/DataInitializer.java" <<'JAVA'
package com.example.productservice.config;

import com.example.productservice.model.Product;
import com.example.productservice.repository.ProductRepository;
import org.springframework.boot.CommandLineRunner;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class DataInitializer {
    @Bean
    CommandLineRunner loadSampleProducts(ProductRepository repository) {
        return args -> {
            if (repository.count() == 0) {
                repository.save(new Product("Laptop", "16GB RAM, 512GB SSD", 55000.0));
                repository.save(new Product("Wireless Mouse", "Optical wireless mouse", 750.0));
                repository.save(new Product("Keyboard", "USB mechanical keyboard", 1800.0));
            }
        };
    }
}
JAVA

cat > "$PROJECT/src/main/resources/application.properties" <<'PROP'
server.port=8080
spring.application.name=product-service
spring.datasource.url=jdbc:h2:mem:productdb
spring.datasource.driverClassName=org.h2.Driver
spring.datasource.username=sa
spring.datasource.password=
spring.jpa.database-platform=org.hibernate.dialect.H2Dialect
spring.jpa.hibernate.ddl-auto=update
spring.h2.console.enabled=true
spring.h2.console.path=/h2-console
PROP

# Build application.
(cd "$PROJECT" && mvn -q clean package -DskipTests)

JAR_FILE="$(find "$PROJECT/target" -maxdepth 1 -type f -name '*.jar' ! -name '*-sources.jar' ! -name '*-javadoc.jar' | head -n 1)"
[[ -n "$JAR_FILE" ]] || { echo "ERROR: Application JAR was not generated."; exit 1; }

# Run in background so it remains active after this script exits.
nohup java -jar "$JAR_FILE" > "$LOG_FILE" 2>&1 </dev/null &
APP_PID=$!
echo "$APP_PID" > "$PID_FILE"

echo "Waiting for Product REST API to start..."
READY=0
for attempt in $(seq 1 60); do
    if curl -fsS "http://localhost:${PORT}/api/products" >/dev/null 2>&1; then
        READY=1
        break
    fi
    if ! kill -0 "$APP_PID" 2>/dev/null; then
        echo "Application failed to start. Recent log output:"
        tail -n 60 "$LOG_FILE" || true
        exit 1
    fi
    sleep 2
done

if [[ "$READY" -ne 1 ]]; then
    echo "Application did not become ready. Recent log output:"
    tail -n 60 "$LOG_FILE" || true
    exit 1
fi

echo
echo "Experiment 6 REST API is running in the background."
echo "GET all products:     http://localhost:8080/api/products"
echo "GET product by ID:    http://localhost:8080/api/products/1"
echo "H2 console:           http://localhost:8080/h2-console"
echo "JDBC URL:             jdbc:h2:mem:productdb"
echo "Username:             sa"
echo "Password:             (leave blank)"
echo "Project folder:       $PROJECT"
echo "Log file:             $LOG_FILE"
echo "PID file:             $PID_FILE"
echo
echo "Stop application with:"
echo "kill \$(cat \"$PID_FILE\")"
echo
echo "CRUD testing examples:"
echo "POST http://localhost:8080/api/products"
echo 'Body: {"name":"Gaming Laptop","description":"High performance 16GB RAM SSD","price":1299.99}'
echo "PUT http://localhost:8080/api/products/1"
echo 'Body: {"name":"Gaming Laptop Pro","description":"Updated specs: 32GB RAM SSD","price":1499.99}'
echo "DELETE http://localhost:8080/api/products/1"

set +x
