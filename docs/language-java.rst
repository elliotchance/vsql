.. vernacular: checked

Java
====

`vsql-java <https://github.com/elliotchance/vsql-java>`_ is a JDBC driver. It
uses libvsql (see :doc:`language-c`). The jar has libvsql for Linux, macOS
(ARM64 and x86-64) and Windows (x86-64). Thus, you do not install other
software.

The URL is ``jdbc:vsql:`` followed by the path of the database file, or
``jdbc:vsql::memory:``. If the file does not exist, the driver creates it. A
``:memory:`` database exists only while the connection is open. The README of
the repository describes transactions and the Java type of each SQL type.

.. contents::

Requirements
------------

- Java 22 or later.
- Linux with glibc 2.17 or later, macOS 11 or later, or Windows 10 or later.

The driver calls libvsql with the
`Foreign Function and Memory API <https://openjdk.org/jeps/454>`_. This API
needs native access (``--enable-native-access=ALL-UNNAMED``). Without it, the
JVM shows a warning.

Example
-------

The jar is on Maven Central. A Maven project adds it with:

.. code-block:: xml

   <dependency>
     <groupId>io.github.elliotchance</groupId>
     <artifactId>vsql</artifactId>
     <version>1.4.6</version>
   </dependency>

The jar has no dependencies. Thus, this example does not need Maven or Gradle.
Download the jar from Maven Central:

.. code-block:: sh

   mkdir example && cd example
   curl -LO https://repo1.maven.org/maven2/io/github/elliotchance/vsql/1.4.6/vsql-1.4.6.jar

Save this as ``Example.java``:

.. code-block:: java

   import java.sql.Connection;
   import java.sql.DriverManager;
   import java.sql.PreparedStatement;
   import java.sql.ResultSet;
   import java.sql.SQLException;
   import java.sql.Statement;

   public class Example {
       public static void main(String[] args) throws SQLException {
           try (Connection conn = DriverManager.getConnection("jdbc:vsql::memory:")) {
               try (Statement s = conn.createStatement()) {
                   s.execute("CREATE TABLE products (id INTEGER, name VARCHAR(50))");
               }

               try (PreparedStatement s = conn.prepareStatement(
                       "INSERT INTO products (id, name) VALUES (?, ?)")) {
                   s.setInt(1, 1);
                   s.setString(2, "Bolt");
                   s.executeUpdate();
                   s.setInt(1, 2);
                   s.setString(2, "Nut");
                   s.executeUpdate();
               }

               try (Statement s = conn.createStatement();
                       ResultSet rs = s.executeQuery("SELECT id, name FROM products ORDER BY id")) {
                   while (rs.next()) {
                       System.out.println(rs.getInt("id") + " " + rs.getString("name"));
                   }
               }
           }
       }
   }

Then run it:

.. code-block:: sh

   java --enable-native-access=ALL-UNNAMED -cp vsql-1.4.6.jar Example.java

Which prints:

.. code-block:: text

   1 Bolt
   2 Nut
