import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:mysql_client/mysql_client.dart';

import '../models/ssh_config.dart';
import '../models/db_config.dart';
import 'connection_manager.dart';
import '../utils/logger.dart';

class DatabaseService {
  // Singleton instance
  static final DatabaseService _instance = DatabaseService._internal();

  factory DatabaseService() {
    return _instance;
  }

  DatabaseService._internal();

  // Short timeouts to prevent hanging ("바보됨")
  static const Duration _sshConnectTimeout = Duration(seconds: 4);
  static const Duration _sshAuthTimeout = Duration(seconds: 4);
  static const Duration _sshForwardTimeout = Duration(seconds: 3);
  static const int _dbConnectTimeoutMs = 3000;
  static const Duration _queryTimeout = Duration(seconds: 5);
  static const Duration _bulkTimeout = Duration(minutes: 5);
  static const Duration _statementTimeout = Duration(seconds: 60);

  SSHClient? _sshClient;
  MySQLConnection? _dbConnection;
  ServerSocket? _forwardingServer;

  // Config storage for auto-reconnect
  SSHConfig? _lastSshConfig;
  DBConfig? _lastDbConfig;
  int _lastLocalForwardPort = 3307;

  // Reconnection lock to prevent concurrent attempts
  Future<void>? _reconnectFuture;

  bool get isConnected => _dbConnection != null && _dbConnection!.connected;

  Future<void> connect(
    SSHConfig? sshConfig,
    DBConfig dbConfig, {
    int localForwardPort = 3307,
  }) async {
    // Store configs for future reconnects
    _lastSshConfig = sshConfig;
    _lastDbConfig = dbConfig;
    _lastLocalForwardPort = localForwardPort;

    // Determine connection candidates
    final candidates = <String>[dbConfig.host];

    if (sshConfig != null) {
      // If tunneling, we might want to try loopback addresses on the remote server
      if (dbConfig.host != '127.0.0.1' && !candidates.contains('127.0.0.1')) {
        candidates.add('127.0.0.1');
      }
      if (dbConfig.host != 'localhost' && !candidates.contains('localhost')) {
        candidates.add('localhost');
      }
    }

    Object? lastError; // Keep track of the last error to throw if all fail

    for (final hostCandidate in candidates) {
      try {
        print('simlog Attempting connection to DB host: $hostCandidate ...');
        final configToUse = DBConfig(
          host: hostCandidate,
          port: dbConfig.port,
          username: dbConfig.username,
          password: dbConfig.password,
          databaseName: dbConfig.databaseName,
        );

        await _attemptConnection(sshConfig, configToUse, localForwardPort);
        print('simlog Connected successfully using host: $hostCandidate');

        // If no database was specified, auto-select the first non-system database
        if (configToUse.databaseName.trim().isEmpty) {
          try {
            final defaultDb = await _selectDefaultDatabase();
            if (defaultDb != null) {
              _lastDbConfig = DBConfig(
                host: configToUse.host,
                port: configToUse.port,
                username: configToUse.username,
                password: configToUse.password,
                databaseName: defaultDb,
              );
            } else {
              _lastDbConfig = configToUse;
            }
          } catch (e) {
            print('simlog Failed to auto-select default database: $e');
            _lastDbConfig = configToUse;
          }
        } else {
          _lastDbConfig = configToUse; // Save successful host configuration
        }
        return; // Success!
      } catch (e) {
        print('simlog Failed to connect to $hostCandidate: $e');
        lastError = e;

        // Cleanup before next attempt
        try {
          await _dbConnection?.close();
        } catch (_) {}
        try {
          await _forwardingServer?.close();
        } catch (_) {}
        try {
          _sshClient?.close();
        } catch (_) {}
        _sshClient = null;

        // If SSH connection/auth itself failed, trying other DB hosts is pointless; fail fast!
        if (sshConfig != null && _isSshFailure(e)) {
          print('simlog SSH connection failed. Skipping remaining DB host candidates.');
          break;
        }
      }
    }

    // If we get here, all attempts failed
    print('simlog All connection attempts failed. Last error: $lastError');
    if (lastError != null) throw lastError;
  }

  bool _isSshFailure(Object error) {
    final str = error.toString().toLowerCase();
    return str.contains('ssh') ||
        str.contains('connection refused') ||
        str.contains('timed out') ||
        str.contains('timeout') ||
        str.contains('host unreachable') ||
        str.contains('network unreachable');
  }

  static const Set<String> systemDatabases = {
    'information_schema',
    'mysql',
    'performance_schema',
    'sys',
  };

  Future<String?> _selectDefaultDatabase() async {
    final dbs = await getDatabases();
    final userDbs = dbs
        .where((db) => !systemDatabases.contains(db.toLowerCase().trim()))
        .toList();

    final targetDb = userDbs.isNotEmpty
        ? userDbs.first
        : (dbs.isNotEmpty ? dbs.first : null);

    if (targetDb != null && targetDb.isNotEmpty) {
      print('Auto-selecting default database: $targetDb');
      await changeDatabase(targetDb);
      return targetDb;
    }
    return null;
  }

  Future<void> _attemptConnection(
    SSHConfig? sshConfig,
    DBConfig dbConfig,
    int localForwardPort,
  ) async {
    if (sshConfig != null) {
      print('Connecting to SSH Jump Host: ${sshConfig.host}:${sshConfig.port}...');

      final socket = await SSHSocket.connect(
        sshConfig.host,
        sshConfig.port,
        timeout: _sshConnectTimeout,
      );

      _sshClient = SSHClient(
        socket,
        username: sshConfig.username,
        onPasswordRequest: () {
          return sshConfig.password;
        },
        identities: sshConfig.privateKey != null
            ? _parseSshKeys(sshConfig.privateKey!, sshConfig.password)
            : [],
      );

      print('SSH Client created. Authenticating...');
      await _sshClient!.authenticated.timeout(_sshAuthTimeout);

      print('SSH Connected & Authenticated. Setting up tunnel...');

      if (_forwardingServer != null) {
        try {
          await _forwardingServer!.close();
        } catch (_) {}
      }

      try {
        _forwardingServer = await ServerSocket.bind(
          '127.0.0.1',
          localForwardPort,
        );
      } catch (e) {
        print(
          'simlog Failed to bind local port $localForwardPort, trying random port...',
        );
        _forwardingServer = await ServerSocket.bind('127.0.0.1', 0);
        localForwardPort = _forwardingServer!.port;
      }

      _forwardingServer!.listen((clientSocket) async {
        print('simlog Tunnel: Client connected to local port $localForwardPort');
        try {
          print(
            'simlog Tunnel: Requesting forwarding to ${dbConfig.host}:${dbConfig.port}...',
          );
          if (_sshClient == null || _sshClient!.isClosed) {
            throw Exception('SSH client is closed or not available');
          }
          final channel = await _sshClient!
              .forwardLocal(dbConfig.host, dbConfig.port)
              .timeout(_sshForwardTimeout);
          print('simlog Tunnel: Forwarding channel accepted by remote SSH server.');

          clientSocket.listen(
            (data) {
              print('simlog Tunnel: Client -> Remote (${data.length} bytes)');
              channel.sink.add(data);
            },
            onDone: () {
              print('simlog Tunnel: Client connection closed');
              channel.close();
            },
            onError: (e) {
              print('simlog Tunnel: Client socket error: $e');
              channel.close();
            },
          );

          channel.stream.listen(
            (data) {
              print('simlog Tunnel: Remote -> Client (${data.length} bytes)');
              clientSocket.add(data);
            },
            onDone: () {
              print('simlog Tunnel: Remote channel closed');
              clientSocket.destroy(); // Force release
            },
            onError: (e) {
              print('simlog Tunnel: Remote channel error: $e');
              clientSocket.destroy(); // Force release
            },
          );
        } catch (e) {
          print('simlog Tunnel forwarding error: $e');
          clientSocket.destroy();
        }
      });

      print(
        'simlog Tunnel established on 127.0.0.1:$localForwardPort -> ${dbConfig.host}:${dbConfig.port}',
      );
    } else {
      print('simlog SSH Config not provided. Connecting directly to database...');
    }

    print('simlog Connecting to Database${sshConfig != null ? ' via Tunnel' : ''}...');

    final targetHost = sshConfig != null ? '127.0.0.1' : dbConfig.host ;
    final targetPort = sshConfig != null ? localForwardPort : dbConfig.port ;

    print('simlog targetHost/targetPort:${localForwardPort} targetHost:${targetHost} targetPort:${targetPort}');
    print('simlog dbConfig.host:${dbConfig.host} dbConfig.port:${dbConfig.port} ');

    // Delay to ensure tunnel is ready
    await Future.delayed(const Duration(milliseconds: 300)); 

    print('simlog Connecting to DatabaseClient...');
    _dbConnection = await MySQLConnection.createConnection(
      host: targetHost,
      port: targetPort,
      userName: dbConfig.username,
      password: dbConfig.password,
      databaseName: dbConfig.databaseName.trim().isNotEmpty ? dbConfig.databaseName.trim() : null,
      secure: false,
    );

    await _dbConnection!.connect(timeoutMs: _dbConnectTimeoutMs);

    print('Database Connected successfully!');
  }

  List<SSHKeyPair> _parseSshKeys(String pem, String? passphrase) {
    try {
      return SSHKeyPair.fromPem(pem);
    } catch (_) {
      if (passphrase != null && passphrase.isNotEmpty) {
        return SSHKeyPair.fromPem(pem, passphrase);
      }
      rethrow;
    }
  }

  Future<void> disconnect({bool clearCredentials = true}) async {
    print('Disconnecting (clearCredentials: $clearCredentials)...');
    if (clearCredentials) {
      _lastSshConfig = null;
      _lastDbConfig = null;
    }

    try {
      await _dbConnection?.close();
    } catch (e) {
      print('Error closing DB: $e');
    }
    _dbConnection = null;

    try {
      await _forwardingServer?.close();
    } catch (e) {
      print('Error closing Server: $e');
    }
    _forwardingServer = null;

    try {
      _sshClient?.close();
    } catch (e) {
      print('Error closing SSH: $e');
    }
    _sshClient = null;

    print('Disconnected.');
  }

  // Helper method to reconnect using stored credentials
  Future<void> reconnect() async {
    if (_reconnectFuture != null) {
      print('Reconnection already in progress, waiting...');
      return _reconnectFuture;
    }

    _reconnectFuture = _doReconnect();
    try {
      await _reconnectFuture;
    } finally {
      _reconnectFuture = null;
    }
  }

  Future<void> _doReconnect() async {
    if (_lastDbConfig == null) {
      throw Exception('No connection configuration stored to reconnect.');
    }
    print('Auto-reconnecting with short timeout...');

    final manager = ConnectionManager();
    manager.statusNotifier.value = ConnectionStatus.connecting;

    try {
      await connect(
        _lastSshConfig,
        _lastDbConfig!,
        localForwardPort: _lastLocalForwardPort,
      ).timeout(const Duration(seconds: 5));

      manager.statusNotifier.value = ConnectionStatus.connected;
      print('Auto-reconnect successful.');
    } catch (e) {
      print('Auto-reconnect failed: $e');
      manager.statusNotifier.value = ConnectionStatus.error;
      manager.errorNotifier.value = e.toString();
      rethrow;
    }
  }

  // Wrapper for database operations with short timeouts and single auto-reconnect
  Future<T> _executeWithRetry<T>(
    Future<T> Function() operation, {
    Duration timeout = _queryTimeout,
  }) async {
    if (_dbConnection == null || !_dbConnection!.connected) {
      if (_lastDbConfig != null) {
        print('Database connection lost. Attempting auto-reconnect...');
        await reconnect();
      } else {
        throw Exception('Database is not connected. Please connect first.');
      }
    }

    try {
      return await operation().timeout(timeout);
    } catch (e) {
      if (_isConnectionError(e) && _lastDbConfig != null) {
        Log.warning('Connection error or timeout detected ($e). Attempting auto-reconnect...');
        try {
          await disconnect(clearCredentials: false);
          await reconnect();
          print('Auto-reconnect successful. Retrying operation...');
          return await operation().timeout(timeout);
        } catch (retryError) {
          print('Auto-reconnect failed: $retryError');
          _dbConnection = null;
          throw Exception('Connection lost. Reconnect failed: $retryError');
        }
      }
      rethrow;
    }
  }

  bool _isConnectionError(dynamic e) {
    if (e is TimeoutException) return true;
    final errorStr = e.toString().toLowerCase();
    return errorStr.contains('socketexception') ||
        errorStr.contains('broken pipe') ||
        errorStr.contains('connection closed') ||
        errorStr.contains('connection reset') ||
        errorStr.contains('handshake failed') ||
        errorStr.contains('is not connected') ||
        errorStr.contains('timed out') ||
        errorStr.contains('timeout');
  }

  Future<IResultSet> executeQuery(
    String query, [
    Map<String, dynamic>? params,
  ]) async {
    return await _executeWithRetry(() => _dbConnection!.execute(query, params));
  }

  Future<List<Map<String, String>>> getTables() async {
    return await _executeWithRetry(() async {
      final query = """
        SELECT 
          TABLE_NAME,
          TABLE_COMMENT,
          ROUND((DATA_LENGTH + INDEX_LENGTH) / 1024 / 1024, 2) AS SIZE_MB,
          TABLE_ROWS,
          CREATE_TIME
        FROM 
          information_schema.TABLES
        WHERE 
          TABLE_SCHEMA = DATABASE()
        ORDER BY 
          TABLE_NAME ASC
      """;

      final results = await _dbConnection!.execute(query);
      final tables = <Map<String, String>>[];

      for (var row in results.rows) {
        tables.add({
          'name': row.colAt(0) ?? '',
          'comment': row.colAt(1) ?? '',
          'size_mb': row.colAt(2) ?? '0',
          'rows': row.colAt(3) ?? '0',
          'created': row.colAt(4) ?? '',
        });
      }
      return tables;
    });
  }

  Future<List<Map<String, String>>> getTableSchema(String tableName) async {
    return await _executeWithRetry(() async {
      final query = "DESCRIBE $tableName";
      final results = await _dbConnection!.execute(query);

      final schema = <Map<String, String>>[];
      for (var row in results.rows) {
        schema.add({
          'Field': row.colAt(0) ?? '',
          'Type': row.colAt(1) ?? '',
          'Null': row.colAt(2) ?? '',
          'Key': row.colAt(3) ?? '',
          'Default': row.colAt(4) ?? '',
          'Extra': row.colAt(5) ?? '',
        });
      }
      return schema;
    });
  }

  Future<List<String>> getDatabases() async {
    return await _executeWithRetry(() async {
      final results = await _dbConnection!.execute("SHOW DATABASES");
      final databases = <String>[];
      for (var row in results.rows) {
        databases.add(row.colAt(0) ?? '');
      }
      return databases;
    });
  }

  Future<void> changeDatabase(String dbName) async {
    await _executeWithRetry(() => _dbConnection!.execute("USE $dbName"));
  }

  Future<String> getCurrentDatabase() async {
    return await _executeWithRetry(() async {
      final results = await _dbConnection!.execute("SELECT DATABASE()");
      if (results.rows.isNotEmpty) {
        return results.rows.first.colAt(0) ?? '';
      }
      return '';
    });
  }

  Future<String> exportTableToSql(String tableName) async {
    return await _executeWithRetry(() async {
      final sb = StringBuffer();
      sb.writeln('-- SQL Dump for table: $tableName');
      sb.writeln('-- Generated by Database Dashboard');
      sb.writeln('SET FOREIGN_KEY_CHECKS=0;');
      sb.writeln();

      // 1. Get Create Table
      try {
        final createResult = await _dbConnection!.execute(
          "SHOW CREATE TABLE `$tableName`",
        );
        if (createResult.rows.isNotEmpty) {
          sb.writeln('DROP TABLE IF EXISTS `$tableName`;');
          sb.writeln(createResult.rows.first.colAt(1));
          sb.writeln(';');
          sb.writeln();
        }
      } catch (e) {
        sb.writeln('-- Error getting create table: $e');
      }

      // 2. Get Data
      try {
        final dataResult = await _dbConnection!.execute(
          "SELECT * FROM `$tableName`",
        );
        if (dataResult.rows.isNotEmpty) {
          sb.writeln('LOCK TABLES `$tableName` WRITE;');
          sb.writeln('/*!40000 ALTER TABLE `$tableName` DISABLE KEYS */;');

          const int batchSize = 100;
          final rowsList = dataResult.rows.toList();
          for (var start = 0; start < rowsList.length; start += batchSize) {
            final end = (start + batchSize) > rowsList.length
                ? rowsList.length
                : start + batchSize;
            final batchTuples = <String>[];

            for (var r = start; r < end; r++) {
              final row = rowsList[r];
              final values = <String>[];
              for (var val in row.assoc().values) {
                if (val == null) {
                  values.add('NULL');
                } else {
                  final escaped = val
                      .replaceAll(r'\', r'\\')
                      .replaceAll("'", "''");
                  values.add("'$escaped'");
                }
              }
              batchTuples.add('(${values.join(', ')})');
            }

            sb.writeln(
              "INSERT INTO `$tableName` VALUES\n${batchTuples.join(',\n')};",
            );
          }

          sb.writeln('/*!40000 ALTER TABLE `$tableName` ENABLE KEYS */;');
          sb.writeln('UNLOCK TABLES;');
        }
      } catch (e) {
        sb.writeln('-- Error getting data: $e');
      }

      sb.writeln('SET FOREIGN_KEY_CHECKS=1;');
      return sb.toString();
    }, timeout: _bulkTimeout);
  }

  Future<String> exportTableToCsv(String tableName) async {
    return await _executeWithRetry(() async {
      final sb = StringBuffer();
      final dataResult = await _dbConnection!.execute(
        "SELECT * FROM `$tableName`",
      );

      if (dataResult.cols.isNotEmpty) {
        sb.writeln(dataResult.cols.map((c) => '"${c.name}"').join(','));
        for (var row in dataResult.rows) {
          final values = <String>[];
          for (var val in row.assoc().values) {
            if (val == null) {
              values.add('');
            } else {
              final escaped = val.replaceAll('"', '""');
              values.add('"$escaped"');
            }
          }
          sb.writeln(values.join(','));
        }
      }
      return sb.toString();
    }, timeout: _bulkTimeout);
  }

  Future<void> deleteRow(
    String tableName,
    String pkColumn,
    dynamic pkValue,
  ) async {
    await _executeWithRetry(() async {
      final query = "DELETE FROM `$tableName` WHERE `$pkColumn` = :pk";
      await _dbConnection!.execute(query, {'pk': pkValue});
    });
  }

  Future<void> insertRow(String tableName, Map<String, dynamic> data) async {
    await _executeWithRetry(() async {
      final columns = data.keys.map((k) => "`$k`").join(', ');
      final placeholders = data.keys.map((k) => ":$k").join(', ');
      final query =
          "INSERT INTO `$tableName` ($columns) VALUES ($placeholders)";
      await _dbConnection!.execute(query, data);
    });
  }

  Future<void> updateRow(
    String tableName,
    String pkColumn,
    dynamic pkValue,
    Map<String, dynamic> data,
  ) async {
    await _executeWithRetry(() async {
      final setClause = data.keys.map((k) => "`$k` = :$k").join(', ');
      final query =
          "UPDATE `$tableName` SET $setClause WHERE `$pkColumn` = :pkValue";
      final params = Map<String, dynamic>.from(data);
      params['pkValue'] = pkValue;
      await _dbConnection!.execute(query, params);
    });
  }

  Future<String> getTableDDL(String tableName) async {
    return await _executeWithRetry(() async {
      final createResult = await _dbConnection!.execute(
        "SHOW CREATE TABLE `$tableName`",
      );
      if (createResult.rows.isNotEmpty) {
        return createResult.rows.first.colAt(1) ?? '-- DDL not found';
      }
      return '-- DDL not found';
    });
  }

  /// Dumps the given tables (structure + data) into a single SQL script.
  Future<String> dumpTables(
    List<String> tableNames, {
    void Function(int done, int total, String table)? onProgress,
  }) async {
    final dbName = await getCurrentDatabase();
    final sb = StringBuffer();
    sb.writeln('-- MyDB SQL Dump');
    sb.writeln('-- Database: $dbName');
    sb.writeln('-- Generated: ${DateTime.now().toIso8601String()}');
    sb.writeln('-- Tables: ${tableNames.length}');
    sb.writeln();
    sb.writeln('SET NAMES utf8mb4;');
    sb.writeln();

    for (var i = 0; i < tableNames.length; i++) {
      final table = tableNames[i];
      onProgress?.call(i, tableNames.length, table);
      sb.writeln(await exportTableToSql(table));
      sb.writeln();
    }
    onProgress?.call(tableNames.length, tableNames.length, '');
    return sb.toString();
  }

  /// Executes SQL statements one by one. Returns the number of executed
  /// statements. When [stopOnError] is false, failing statements are collected
  /// in [errors] and execution continues.
  Future<int> executeStatements(
    List<String> statements, {
    bool stopOnError = true,
    List<String>? errors,
    void Function(int done, int total)? onProgress,
  }) async {
    var executed = 0;
    for (var i = 0; i < statements.length; i++) {
      onProgress?.call(i, statements.length);
      try {
        await _executeWithRetry(
          () => _dbConnection!.execute(statements[i]),
          timeout: _statementTimeout,
        );
        executed++;
      } catch (e) {
        final preview = statements[i].length > 80
            ? '${statements[i].substring(0, 80)}...'
            : statements[i];
        final msg = 'Statement ${i + 1}: $e\n  -> $preview';
        if (stopOnError) {
          throw Exception(msg);
        }
        errors?.add(msg);
      }
    }
    onProgress?.call(statements.length, statements.length);
    return executed;
  }

  /// Inserts CSV rows into [tableName]. [values] entries of `null` are stored
  /// as SQL NULL. Returns the number of inserted rows.
  Future<int> importRows(
    String tableName,
    List<String> columns,
    List<List<String?>> values, {
    List<String>? errors,
    void Function(int done, int total)? onProgress,
  }) async {
    final colSql = columns.map((c) => '`${c.replaceAll('`', '``')}`').join(', ');
    final placeholders =
        List.generate(columns.length, (i) => ':p$i').join(', ');
    final query =
        'INSERT INTO `${tableName.replaceAll('`', '``')}` ($colSql) VALUES ($placeholders)';

    var inserted = 0;
    for (var r = 0; r < values.length; r++) {
      onProgress?.call(r, values.length);
      final row = values[r];
      final params = <String, dynamic>{};
      for (var i = 0; i < columns.length; i++) {
        params['p$i'] = i < row.length ? row[i] : null;
      }
      try {
        await _executeWithRetry(() => _dbConnection!.execute(query, params));
        inserted++;
      } catch (e) {
        errors?.add('Row ${r + 1}: $e');
      }
    }
    onProgress?.call(values.length, values.length);
    return inserted;
  }

  Future<void> truncateTable(String tableName) async {
    await _executeWithRetry(
      () => _dbConnection!.execute("TRUNCATE TABLE `$tableName`"),
    );
  }

  Future<void> dropTable(String tableName) async {
    await _executeWithRetry(
      () => _dbConnection!.execute("DROP TABLE `$tableName`"),
    );
  }
}
