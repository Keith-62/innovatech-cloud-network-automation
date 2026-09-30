<?php
$host = getenv("DB_HOST");
$user = getenv("DB_USER");
$pass = getenv("DB_PASS");

$conn = new mysqli($host, $user, $pass);

if ($conn->connect_error) {
    die("Connection failed: " . $conn->connect_error);
}

$conn->query("CREATE DATABASE IF NOT EXISTS innovatech_demo");
$conn->select_db("innovatech_demo");
$conn->query("CREATE TABLE IF NOT EXISTS visits (id INT AUTO_INCREMENT PRIMARY KEY, visited_at DATETIME)");
$conn->query("INSERT INTO visits (visited_at) VALUES (NOW())");

$result = $conn->query("SELECT id, visited_at FROM visits ORDER BY id DESC LIMIT 10");

echo "<h1>Innovatech Solutions - Database Connection Test</h1>";
echo "<p>This page connects to the MySQL database, adds a new row every time it loads, then reads the rows back.</p>";
echo "<table border='1' cellpadding='5'><tr><th>ID</th><th>Visited At</th></tr>";
while ($row = $result->fetch_assoc()) {
    echo "<tr><td>" . $row["id"] . "</td><td>" . $row["visited_at"] . "</td></tr>";
}
echo "</table>";

$conn->close();
?>
