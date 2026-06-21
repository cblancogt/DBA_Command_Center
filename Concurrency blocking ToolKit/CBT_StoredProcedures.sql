
/*
DBA Command Center - CBACC
Concurrency Blocking Toolkit (CBACC)
Stored Procedure Pack v1.0
Autor: Carlos Roberto | C13
Motor objetivo: SQL Server 2017+
Nombre de objetos: CBACC_<nombre>_sp

Notas:
- No usa prefijo sp_ para evitar conflicto conceptual con procedimientos del sistema.
- Crea una base utilitaria llamada CBACC si no existe.
- No crea tablas de negocio/laboratorio del cliente.
- Solo crea tablas internas del toolkit para auditoria e incidentes.
*/

USE master;
GO

IF DB_ID(N'CBACC') IS NULL
BEGIN
    CREATE DATABASE CBACC;
END
GO

USE CBACC;
GO

IF OBJECT_ID(N'dbo.toolkit_audit_log', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.toolkit_audit_log
    (
        log_id          INT IDENTITY(1,1) PRIMARY KEY,
        action_type     VARCHAR(50)     NOT NULL,
        session_id      INT             NULL,
        executed_by     NVARCHAR(128)   NOT NULL DEFAULT SUSER_SNAME(),
        action_detail   NVARCHAR(MAX)   NULL,
        severity        VARCHAR(20)     NOT NULL DEFAULT 'INFO',
        dimension       VARCHAR(20)     NOT NULL DEFAULT 'TEC',
        captured_at     DATETIME2       NOT NULL DEFAULT SYSDATETIME()
    );
END
GO

IF OBJECT_ID(N'dbo.toolkit_incident_log', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.toolkit_incident_log
    (
        incident_id        INT IDENTITY(1,1) PRIMARY KEY,
        incident_type      VARCHAR(50)     NOT NULL,
        duration_sec       INT             NULL,
        sessions_affected  INT             NULL,
        root_cause         NVARCHAR(MAX)   NULL,
        resolution         NVARCHAR(MAX)   NULL,
        business_impact    NVARCHAR(500)   NULL,
        documented_by      NVARCHAR(128)   NOT NULL DEFAULT SUSER_SNAME(),
        created_at         DATETIME2       NOT NULL DEFAULT SYSDATETIME()
    );
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_lock_manager_anatomy_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_lock_manager_anatomy_sp
    Objetivo      : Visualizar los locks activos administrados por SQL Server y su estructura básica.
    Uso           : Comprensión técnica del Lock Manager y validación de locks activos.
    
    Salida        :
    - Tipo de recurso
    - Modo de lock
    - Estado del lock
    - Sesión asociada
    - Objeto/base afectada
    - Detalle del recurso
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Consulta en tiempo real.
    - No modifica datos.
    - Forma parte del Concurrency Blocking Toolkit.
    
    ******************************************************************************/
    

    SELECT
        'LOCK_MANAGER_ANATOMY'          AS toolkit_section,
        GETDATE()                       AS captured_at,
        COUNT(*) OVER()                 AS total_locks,
        l.resource_type                 AS resource_type,
        CASE l.resource_type
            WHEN 'DATABASE' THEN 'Base de datos'
            WHEN 'OBJECT'   THEN 'Tabla u objeto'
            WHEN 'PAGE'     THEN 'Pagina de datos'
            WHEN 'KEY'      THEN 'Clave de indice'
            WHEN 'RID'      THEN 'Fila heap'
            ELSE l.resource_type
        END                             AS resource_type_desc,
        l.request_mode                  AS lock_mode,
        l.request_status                AS lock_status,
        l.request_session_id            AS session_id,
        l.resource_description          AS resource_detail,
        CASE l.resource_type
            WHEN 'OBJECT' THEN OBJECT_NAME(l.resource_associated_entity_id, l.resource_database_id)
            WHEN 'DATABASE' THEN DB_NAME(l.resource_database_id)
            ELSE NULL
        END                             AS object_name,
        DB_NAME(l.resource_database_id) AS database_name,
        l.request_owner_type            AS owner_type
    FROM sys.dm_tran_locks l
    WHERE l.request_session_id >= 50
    ORDER BY l.resource_type, l.request_mode;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_lock_memory_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_lock_memory_sp
    Objetivo      : Medir la memoria utilizada por el Lock Manager.
    Uso           : Validación de presión de memoria asociada a locks.
    
    Salida        :
    - Memory clerk
    - Memoria en KB/MB
    - Memoria total SQL
    - Porcentaje asociado a locks
    - Interpretación del consumo
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Consulta estado interno de memoria.
    - No modifica datos.
    - Útil para analizar presión por locks.
    
    ******************************************************************************/
    

    DECLARE @total_sql_memory_mb DECIMAL(18,2);
    DECLARE @lock_memory_mb DECIMAL(18,2);
    DECLARE @lock_memory_pct DECIMAL(18,2);

    SELECT @total_sql_memory_mb = SUM(pages_kb) / 1024.0
    FROM sys.dm_os_memory_clerks;

    SELECT @lock_memory_mb = ISNULL(SUM(pages_kb) / 1024.0, 0)
    FROM sys.dm_os_memory_clerks
    WHERE type LIKE '%LOCK%';

    SET @lock_memory_pct = (@lock_memory_mb * 100.0) / NULLIF(@total_sql_memory_mb, 0);

    SELECT
        'LOCK_MEMORY'                   AS toolkit_section,
        GETDATE()                       AS captured_at,
        type                            AS memory_clerk_type,
        pages_kb                        AS memory_kb,
        CAST(pages_kb / 1024.0 AS DECIMAL(18,2)) AS memory_mb,
        CAST(@total_sql_memory_mb AS DECIMAL(18,2)) AS total_sql_memory_mb,
        CAST(@lock_memory_mb AS DECIMAL(18,2)) AS total_lock_memory_mb,
        CAST(@lock_memory_pct AS DECIMAL(18,2)) AS lock_memory_pct,
        page_size_in_bytes              AS page_size_bytes,
        CASE
            WHEN type LIKE '%LOCK%' THEN 'Memoria utilizada por el Lock Manager'
            WHEN type = 'MEMORYCLERK_SQLGENERAL' THEN 'Memoria general del motor'
            ELSE 'Otro componente interno'
        END                             AS description,
        CASE
            WHEN @lock_memory_pct < 1 THEN 'Consumo bajo respecto a la memoria total'
            WHEN @lock_memory_pct BETWEEN 1 AND 5 THEN 'Consumo moderado'
            ELSE 'Consumo elevado'
        END                             AS interpretation
    FROM sys.dm_os_memory_clerks
    WHERE type LIKE '%LOCK%'
       OR type = 'MEMORYCLERK_SQLGENERAL'
    ORDER BY pages_kb DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_latch_stats_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_latch_stats_sp
    Objetivo      : Mostrar estadísticas acumuladas de latches internos del motor.
    Uso           : Diferenciar esperas internas del motor frente a bloqueos por locks.
    
    Salida        :
    - Latch class
    - Conteo de esperas
    - Tiempo total de espera
    - Tiempo máximo
    - Promedio
    - Interpretación
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Los latches no son locks.
    - No modifica datos.
    - Sirve para análisis interno del motor.
    
    ******************************************************************************/
    

    SELECT
        'LATCH_STATS' AS toolkit_section,
        GETDATE() AS captured_at,
        latch_class,
        waiting_requests_count AS waiting_count,
        wait_time_ms AS total_wait_ms,
        max_wait_time_ms AS max_wait_ms,
        CASE
            WHEN waiting_requests_count > 0
                THEN CAST(wait_time_ms * 1.0 / waiting_requests_count AS DECIMAL(18,2))
            ELSE 0
        END AS avg_wait_ms,
        CASE
            WHEN latch_class LIKE 'BUFFER%' THEN 'Contencion en paginas del Buffer Pool'
            WHEN latch_class LIKE 'ACCESS%' THEN 'Contencion durante acceso o scan de datos'
            WHEN latch_class LIKE 'FGCB%' THEN 'Posible contencion relacionada con archivos/filegroups'
            WHEN latch_class LIKE 'LOG%' THEN 'Contencion interna relacionada con Transaction Log'
            ELSE 'Otra contencion interna del motor'
        END AS interpretation
    FROM sys.dm_os_latch_stats
    WHERE waiting_requests_count > 0
    ORDER BY wait_time_ms DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_bloqueos_activos_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_bloqueos_activos_sp
    Objetivo      : Identificar sesiones bloqueadas y bloqueadoras activas.
    Uso           : Diagnóstico de incidentes de concurrencia.
    
    Salida        :
    - Sesión bloqueada
    - Sesión bloqueadora
    - Wait Type
    - Wait Resource
    - Query afectada
    - Severidad estimada
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Consulta en tiempo real.
    - No modifica datos.
    - Forma parte del Concurrency Blocking Toolkit.
    
    ******************************************************************************/
    

    SELECT
        'BLOQUEOS_ACTIVOS' AS toolkit_section,
        GETDATE() AS captured_at,
        r.session_id AS blocked_session_id,
        r.blocking_session_id AS blocker_session_id,
        r.wait_type AS wait_type,
        r.wait_time AS wait_time_ms,
        r.wait_time / 1000 AS wait_time_sec,
        r.wait_resource AS wait_resource,
        r.status AS request_status,
        r.command AS command_type,
        DB_NAME(r.database_id) AS database_name,
        SUBSTRING(
            t.text,
            (r.statement_start_offset / 2) + 1,
            (CASE WHEN r.statement_end_offset = -1 THEN DATALENGTH(t.text) ELSE r.statement_end_offset END - r.statement_start_offset) / 2 + 1
        ) AS blocked_query_text,
        SUBSTRING(
            bt.text,
            ISNULL((br.statement_start_offset / 2) + 1, 1),
            ISNULL((CASE WHEN br.statement_end_offset = -1 THEN DATALENGTH(bt.text) ELSE br.statement_end_offset END - br.statement_start_offset) / 2 + 1, 1)
        ) AS blocker_query_text,
        s.login_name AS blocked_login,
        s.host_name AS blocked_host,
        bs.login_name AS blocker_login,
        bs.host_name AS blocker_host,
        s.program_name AS blocked_program,
        bs.program_name AS blocker_program,
        bs.is_user_process AS blocker_is_user_process,
        CASE
            WHEN bs.program_name LIKE '%AlwaysOn%' THEN 'ALERTA_HA: Bloqueo por sincronizacion de replica'
            ELSE 'N/A'
        END AS ha_impact,
        r.open_transaction_count AS blocked_open_tran_count,
        CASE
            WHEN r.wait_time > 60000 THEN 'CRITICAL'
            WHEN r.wait_time > 15000 THEN 'WARNING'
            ELSE 'INFO'
        END AS auto_severity
    FROM sys.dm_exec_requests r
    INNER JOIN sys.dm_exec_sessions s ON r.session_id = s.session_id
    OUTER APPLY sys.dm_exec_sql_text(r.sql_handle) t
    LEFT JOIN sys.dm_exec_requests br ON r.blocking_session_id = br.session_id
    LEFT JOIN sys.dm_exec_sessions bs ON r.blocking_session_id = bs.session_id
    OUTER APPLY sys.dm_exec_sql_text(br.sql_handle) bt
    WHERE r.blocking_session_id <> 0
    ORDER BY r.wait_time DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_cabeza_bloqueo_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_cabeza_bloqueo_sp
    Objetivo      : Identificar la sesión origen de una cadena de bloqueo.
    Uso           : Ubicar rápidamente el posible bloqueador principal durante un incidente.
    
    Salida        :
    - Head blocker session id
    - Login
    - Host
    - Programa
    - Sesiones afectadas
    - Diagnóstico
    - Impacto estimado
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Consulta en tiempo real.
    - No modifica datos.
    - Incluye validación de sesión de usuario o sistema.
    
    ******************************************************************************/
    

    SELECT
        'CABEZA_BLOQUEO' AS toolkit_section,
        GETDATE() AS captured_at,
        s.session_id AS head_blocker_session_id,
        s.is_user_process AS is_user_process,
        CASE WHEN s.is_user_process = 1 THEN 'USER_PROCESS' ELSE 'SYSTEM_PROCESS_NO_KILL' END AS kill_status,
        s.login_name AS login_name,
        s.host_name AS host_name,
        s.program_name AS program_name,
        s.status AS session_status,
        s.last_request_start_time AS last_request_start,
        DATEDIFF(SECOND, s.last_request_start_time, GETDATE()) AS idle_time_sec,
        blocked.blocked_count AS sessions_blocked_count,
        t.text AS last_query_text,
        (SELECT COUNT(*) FROM sys.dm_tran_session_transactions tst WHERE tst.session_id = s.session_id) AS open_tran_count,
        s.original_login_name AS original_login,
        CASE
            WHEN s.is_user_process = 0 THEN 'SYSTEM_PROCESS: No usar KILL. Investigar wait/recurso.'
            WHEN s.status = 'sleeping' THEN 'APP_BUG: Transaccion abierta sin actividad'
            WHEN s.status = 'running' THEN 'QUERY_LENTA: Revisar plan de ejecucion'
            WHEN s.status = 'suspended' THEN 'ESPERANDO_RECURSO: Investigar wait_type'
            ELSE s.status
        END AS diagnosis,
        CONCAT(blocked.blocked_count, ' sesiones detenidas por ',
               DATEDIFF(SECOND, s.last_request_start_time, GETDATE()),
               ' seg = ',
               blocked.blocked_count * DATEDIFF(SECOND, s.last_request_start_time, GETDATE()),
               ' segundos-usuario perdidos') AS business_impact_estimate
    FROM sys.dm_exec_sessions s
    INNER JOIN (
        SELECT blocking_session_id, COUNT(*) AS blocked_count
        FROM sys.dm_exec_requests
        WHERE blocking_session_id <> 0
        GROUP BY blocking_session_id
    ) blocked ON s.session_id = blocked.blocking_session_id
    LEFT JOIN sys.dm_exec_requests r ON s.session_id = r.session_id
    OUTER APPLY sys.dm_exec_sql_text(r.sql_handle) t
    WHERE s.session_id NOT IN (
        SELECT session_id
        FROM sys.dm_exec_requests
        WHERE blocking_session_id <> 0
    )
    ORDER BY blocked.blocked_count DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_locks_por_sesion_sp
    @target_session_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_locks_por_sesion_sp
    Objetivo      : Listar los locks agrupados por sesión, recurso, modo y estado.
    Uso           : Analizar qué locks posee o solicita una sesión específica.
    
    Salida        :
    - Session id
    - Base de datos
    - Tipo de recurso
    - Modo de lock
    - Estado
    - Cantidad de locks
    - Memoria estimada
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Acepta parámetro opcional @target_session_id.
    - No modifica datos.
    - Útil después de identificar el bloqueador.
    
    ******************************************************************************/
    

    SELECT
        'LOCKS_POR_SESION' AS toolkit_section,
        GETDATE() AS captured_at,
        l.request_session_id AS session_id,
        DB_NAME(l.resource_database_id) AS database_name,
        l.resource_type AS resource_type,
        CASE l.resource_type
            WHEN 'DATABASE' THEN 1
            WHEN 'OBJECT' THEN 2
            WHEN 'HOBT' THEN 3
            WHEN 'PAGE' THEN 4
            WHEN 'KEY' THEN 5
            WHEN 'RID' THEN 6
            ELSE 9
        END AS granularity_level,
        l.request_mode AS lock_mode,
        CASE l.request_mode
            WHEN 'S' THEN 'Shared: lectura, compatible con otros S'
            WHEN 'X' THEN 'Exclusive: escritura, bloquea cambios incompatibles'
            WHEN 'U' THEN 'Update: busqueda pre-update'
            WHEN 'IS' THEN 'Intent Shared: señala S en nivel inferior'
            WHEN 'IX' THEN 'Intent Exclusive: señala X en nivel inferior'
            WHEN 'SIX' THEN 'Shared + Intent Exclusive'
            WHEN 'Sch-S' THEN 'Schema Stability'
            WHEN 'Sch-M' THEN 'Schema Modify'
            ELSE l.request_mode
        END AS lock_mode_explanation,
        l.request_status AS lock_status,
        COUNT(*) AS lock_count,
        CASE WHEN l.resource_type = 'OBJECT'
            THEN OBJECT_NAME(l.resource_associated_entity_id, l.resource_database_id)
            ELSE NULL
        END AS object_name,
        COUNT(*) * 96 AS estimated_lock_memory_bytes
    FROM sys.dm_tran_locks l
    WHERE l.request_session_id >= 50
      AND (@target_session_id IS NULL OR l.request_session_id = @target_session_id)
    GROUP BY
        l.request_session_id,
        l.resource_database_id,
        l.resource_type,
        l.request_mode,
        l.request_status,
        CASE WHEN l.resource_type = 'OBJECT'
            THEN OBJECT_NAME(l.resource_associated_entity_id, l.resource_database_id)
            ELSE NULL
        END
    ORDER BY l.request_session_id, granularity_level;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_top_waits_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_top_waits_sp
    Objetivo      : Mostrar los principales wait types acumulados del servidor.
    Uso           : Obtener visión histórica de cuellos de botella desde el último reinicio o limpieza de waits.
    
    Salida        :
    - Wait type
    - Categoría
    - Componente del motor
    - Conteo
    - Tiempo total
    - Resource wait
    - Signal wait
    - Porcentaje
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Es histórico acumulado.
    - No representa solo el momento actual.
    - No modifica datos.
    
    ******************************************************************************/
    

    WITH waits_filtered AS
    (
        SELECT
            wait_type,
            wait_time_ms,
            signal_wait_time_ms,
            wait_time_ms - signal_wait_time_ms AS resource_wait_time_ms,
            waiting_tasks_count
        FROM sys.dm_os_wait_stats
        WHERE wait_type NOT IN (
            'CLR_SEMAPHORE','LAZYWRITER_SLEEP','RESOURCE_QUEUE',
            'SQLTRACE_BUFFER_FLUSH','SLEEP_TASK','SLEEP_SYSTEMTASK',
            'WAITFOR','LOGMGR_QUEUE','CHECKPOINT_QUEUE',
            'REQUEST_FOR_DEADLOCK_SEARCH','XE_TIMER_EVENT',
            'XE_DISPATCH_QUEUE','FT_IFTS_SCHEDULER_IDLE_WAIT',
            'BROKER_TO_FLUSH','BROKER_TASK_STOP','CLR_MANUAL_EVENT',
            'CLR_AUTO_EVENT','DISPATCHER_QUEUE_SEMAPHORE',
            'TRACEWRITE','XE_LIVE_TARGET_TVF','BROKER_EVENTHANDLER',
            'DBMIRROR_EVENTS_QUEUE','DBMIRRORING_CMD',
            'DIRTY_PAGE_POLL','HADR_FILESTREAM_IOMGR_IOCOMPLETION',
            'ONDEMAND_TASK_QUEUE','FT_IFTSHC_MUTEX',
            'SP_SERVER_DIAGNOSTICS_SLEEP',
            'QDS_PERSIST_TASK_MAIN_LOOP_SLEEP',
            'QDS_ASYNC_QUEUE',
            'QDS_CLEANUP_STALE_QUERIES_TASK_MAIN_LOOP_SLEEP',
            'LOGMGR_FLUSH_WAIT','HADR_WORK_QUEUE',
            'HADR_LOGCAPTURE_WAIT','HADR_NOTIFICATION_DEQUEUE',
            'HADR_CLUSAPI_CALL','HADR_TIMER_TASK',
            'WAIT_XTP_OFFLINE_CKPT_NEW_LOG',
            'PWAIT_ALL_COMPONENTS_INITIALIZED',
            'QDS_SHUTDOWN_QUEUE','REDO_THREAD_PENDING_WORK',
            'SQLTRACE_INCREMENTAL_FLUSH_SLEEP',
            'XE_FILE_TARGET_TVF'
        )
        AND wait_time_ms > 0
        AND waiting_tasks_count > 0
    )
    SELECT TOP (25)
        'TOP_WAITS' AS toolkit_section,
        GETDATE() AS captured_at,
        wait_type,
        CASE
            WHEN wait_type LIKE 'LCK%' THEN 'BLOQUEO'
            WHEN wait_type LIKE 'PAGEIOLATCH%' THEN 'DISCO_IO'
            WHEN wait_type LIKE 'PAGELATCH%' THEN 'MEMORIA_CONTENTION'
            WHEN wait_type IN ('CXPACKET','CXCONSUMER','CXSYNC_PORT') THEN 'PARALELISMO'
            WHEN wait_type LIKE 'WRITELOG%' THEN 'TRANSACTION_LOG'
            WHEN wait_type = 'SOS_SCHEDULER_YIELD' THEN 'CPU'
            WHEN wait_type = 'ASYNC_NETWORK_IO' THEN 'RED_CLIENTE'
            WHEN wait_type = 'RESOURCE_SEMAPHORE' THEN 'MEMORIA_GRANT'
            WHEN wait_type LIKE 'HADR%' THEN 'ALWAYS_ON'
            WHEN wait_type LIKE 'LATCH%' THEN 'LATCH'
            ELSE 'OTRO'
        END AS wait_category,
        CASE
            WHEN wait_type LIKE 'LCK%' THEN 'Lock Manager'
            WHEN wait_type LIKE 'PAGELATCH%' THEN 'Buffer Pool in-memory'
            WHEN wait_type LIKE 'PAGEIOLATCH%' THEN 'Buffer Pool / Storage Engine'
            WHEN wait_type LIKE 'WRITELOG%' THEN 'Log Manager / Transaction Log'
            WHEN wait_type LIKE 'CXPACKET%' THEN 'Query Processor parallelism'
            WHEN wait_type = 'SOS_SCHEDULER_YIELD' THEN 'SQLOS Scheduler'
            WHEN wait_type = 'RESOURCE_SEMAPHORE' THEN 'Memory Manager query grants'
            WHEN wait_type LIKE 'HADR%' THEN 'AlwaysOn Transport Layer'
            ELSE 'Varios'
        END AS engine_component,
        waiting_tasks_count,
        wait_time_ms AS total_wait_time_ms,
        wait_time_ms / 1000 AS total_wait_time_sec,
        resource_wait_time_ms AS resource_wait_ms,
        signal_wait_time_ms AS signal_wait_ms,
        CASE WHEN wait_time_ms > 0 THEN CAST(100.0 * signal_wait_time_ms / wait_time_ms AS DECIMAL(5,2)) ELSE 0 END AS signal_wait_pct,
        CASE WHEN waiting_tasks_count > 0 THEN CAST(1.0 * wait_time_ms / waiting_tasks_count AS DECIMAL(12,2)) ELSE 0 END AS avg_wait_ms,
        CAST(100.0 * wait_time_ms / SUM(wait_time_ms) OVER() AS DECIMAL(5,2)) AS total_wait_pct
    FROM waits_filtered
    ORDER BY wait_time_ms DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_waits_ahora_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_waits_ahora_sp
    Objetivo      : Mostrar las sesiones que están esperando en este momento.
    Uso           : Diagnóstico en vivo de esperas activas.
    
    Salida        :
    - Session id
    - Wait type
    - Duración
    - Blocking session id
    - Recurso
    - Login
    - Host
    - Programa
    - Query actual
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Consulta en tiempo real.
    - No modifica datos.
    - Complementa el diagnóstico de bloqueos.
    
    ******************************************************************************/
    

    SELECT
        'WAITS_AHORA' AS toolkit_section,
        GETDATE() AS captured_at,
        wt.session_id,
        wt.wait_type,
        wt.wait_duration_ms,
        wt.blocking_session_id,
        wt.resource_description,
        s.login_name,
        s.host_name,
        s.program_name,
        SUBSTRING(
            t.text,
            (r.statement_start_offset / 2) + 1,
            (CASE WHEN r.statement_end_offset = -1 THEN DATALENGTH(t.text) ELSE r.statement_end_offset END - r.statement_start_offset) / 2 + 1
        ) AS current_query_text
    FROM sys.dm_os_waiting_tasks wt
    INNER JOIN sys.dm_exec_sessions s ON wt.session_id = s.session_id
    LEFT JOIN sys.dm_exec_requests r ON wt.session_id = r.session_id
    OUTER APPLY sys.dm_exec_sql_text(r.sql_handle) t
    WHERE wt.session_id >= 50
    ORDER BY wt.wait_duration_ms DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_transacciones_abiertas_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_transacciones_abiertas_sp
    Objetivo      : Detectar transacciones de usuario abiertas y su duración.
    Uso           : Identificar transacciones largas, dormidas o con posible impacto en bloqueos.
    
    Salida        :
    - Transaction id
    - Session id
    - Duración
    - Tipo de transacción
    - Estado
    - Login
    - Host
    - Diagnóstico
    - Uso de log
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Consulta transacciones activas.
    - No modifica datos.
    - Útil para detectar sesiones con transacción abierta.
    
    ******************************************************************************/
    

    SELECT
        'TRANSACCIONES_ABIERTAS' AS toolkit_section,
        GETDATE() AS captured_at,
        tat.transaction_id,
        s.session_id,
        tat.transaction_begin_time,
        DATEDIFF(SECOND, tat.transaction_begin_time, GETDATE()) AS duration_sec,
        DATEDIFF(MINUTE, tat.transaction_begin_time, GETDATE()) AS duration_min,
        CASE tat.transaction_type
            WHEN 1 THEN 'READ/WRITE'
            WHEN 2 THEN 'READ_ONLY'
            WHEN 3 THEN 'SYSTEM'
            WHEN 4 THEN 'DISTRIBUTED'
            ELSE CAST(tat.transaction_type AS VARCHAR(10))
        END AS transaction_type,
        CASE tat.transaction_state
            WHEN 0 THEN 'NOT_INITIALIZED'
            WHEN 1 THEN 'INITIALIZED_NOT_STARTED'
            WHEN 2 THEN 'ACTIVE'
            WHEN 3 THEN 'ENDED_READ_ONLY'
            WHEN 4 THEN 'COMMITTING'
            WHEN 5 THEN 'PREPARED'
            WHEN 6 THEN 'COMMITTED'
            WHEN 7 THEN 'ROLLING_BACK'
            WHEN 8 THEN 'ROLLED_BACK'
            ELSE CAST(tat.transaction_state AS VARCHAR(10))
        END AS transaction_state,
        s.login_name,
        s.host_name,
        s.program_name,
        s.status AS session_status,
        CASE
            WHEN s.status = 'sleeping' AND tat.transaction_state = 2 THEN 'CRITICAL: Transaccion abierta en sesion dormida'
            WHEN DATEDIFF(MINUTE, tat.transaction_begin_time, GETDATE()) > 10 THEN 'WARNING: Transaccion > 10 min'
            WHEN DATEDIFF(MINUTE, tat.transaction_begin_time, GETDATE()) > 2 THEN 'INFO: Transaccion > 2 min'
            ELSE 'NORMAL'
        END AS diagnostic,
        tdt.database_transaction_log_bytes_used AS log_bytes_used,
        tdt.database_transaction_log_bytes_used / 1024 AS log_kb_used,
        tdt.database_transaction_log_bytes_used / 1048576 AS log_mb_used,
        CASE
            WHEN tdt.database_transaction_log_bytes_used > 104857600 THEN 'ALERTA_HA: Log usage alto'
            ELSE 'OK'
        END AS ha_log_impact,
        t.text AS last_query_text
    FROM sys.dm_tran_active_transactions tat
    INNER JOIN sys.dm_tran_session_transactions tst ON tat.transaction_id = tst.transaction_id
    INNER JOIN sys.dm_exec_sessions s ON tst.session_id = s.session_id
    LEFT JOIN sys.dm_tran_database_transactions tdt ON tat.transaction_id = tdt.transaction_id
    LEFT JOIN sys.dm_exec_requests r ON s.session_id = r.session_id
    OUTER APPLY sys.dm_exec_sql_text(r.sql_handle) t
    WHERE s.session_id >= 50
      AND tat.transaction_type <> 3
    ORDER BY tat.transaction_begin_time ASC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_deadlocks_memoria_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_deadlocks_memoria_sp
    Objetivo      : Leer deadlocks capturados en memoria por system_health.
    Uso           : Revisión rápida de deadlocks recientes en ring buffer.
    
    Salida        :
    - Fecha del deadlock
    - XML del deadlock graph
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - El ring buffer es memoria volátil.
    - Puede perderse al reiniciar.
    - No modifica datos.
    
    ******************************************************************************/
    

    SELECT
        'DEADLOCKS_MEMORIA' AS toolkit_section,
        GETDATE() AS captured_at,
        xdr.value('(@timestamp)[1]', 'DATETIME2') AS deadlock_time,
        xdr.query('(data/value/deadlock)[1]') AS deadlock_graph_xml
    FROM (
        SELECT CAST(target_data AS XML) AS target_data
        FROM sys.dm_xe_session_targets st
        INNER JOIN sys.dm_xe_sessions s ON s.address = st.event_session_address
        WHERE s.name = 'system_health'
          AND st.target_name = 'ring_buffer'
    ) AS data
    CROSS APPLY target_data.nodes('RingBufferTarget/event[@name="xml_deadlock_report"]') AS xed(xdr)
    ORDER BY deadlock_time DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_deadlocks_archivo_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_deadlocks_archivo_sp
    Objetivo      : Leer deadlocks capturados en archivos del system_health.
    Uso           : Análisis post-incidente con mayor persistencia que ring buffer.
    
    Salida        :
    - Fecha del deadlock
    - XML del deadlock graph
    
    Requisitos    :
    - VIEW SERVER STATE
    - Permiso de lectura sobre archivos XE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Lee archivos .xel.
    - No modifica datos.
    - Puede ser más útil para evidencia histórica.
    
    ******************************************************************************/
    

    SELECT
        'DEADLOCKS_ARCHIVO' AS toolkit_section,
        GETDATE() AS captured_at,
        event_data.value('(event/@timestamp)[1]', 'DATETIME2') AS deadlock_time,
        event_data.query('(event/data/value/deadlock)[1]') AS deadlock_graph_xml
    FROM (
        SELECT CAST(event_data AS XML) AS event_data
        FROM sys.fn_xe_file_target_read_file('system_health*.xel', NULL, NULL, NULL)
        WHERE object_name = 'xml_deadlock_report'
    ) AS data
    ORDER BY deadlock_time DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_lock_escalation_sp
    @database_name SYSNAME = NULL
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_lock_escalation_sp
    Objetivo      : Detectar estadísticas de escalamiento de locks por tabla o índice.
    Uso           : Analizar si SQL Server está escalando locks y generando contención.
    
    Salida        :
    - Base de datos
    - Tabla
    - Índice
    - Intentos de escalamiento
    - Escalamientos exitosos
    - Locks de fila/página
    - Contención
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Acepta parámetro opcional @database_name.
    - No modifica datos.
    - Usa DMVs de estadísticas operacionales de índices.
    
    ******************************************************************************/
    

    DECLARE @db SYSNAME = ISNULL(@database_name, DB_NAME());
    DECLARE @sql NVARCHAR(MAX);

    SET @sql = N'
    USE ' + QUOTENAME(@db) + N';

    SELECT
        ''LOCK_ESCALATION'' AS toolkit_section,
        GETDATE() AS captured_at,
        DB_NAME() AS database_name,
        OBJECT_NAME(ios.object_id) AS table_name,
        i.name AS index_name,
        i.type_desc AS index_type,
        ios.index_lock_promotion_attempt_count AS escalation_attempt_count,
        ios.index_lock_promotion_count AS escalation_success_count,
        CASE
            WHEN ios.index_lock_promotion_attempt_count > 0
                THEN CAST(100.0 * ios.index_lock_promotion_count / ios.index_lock_promotion_attempt_count AS DECIMAL(5,2))
            ELSE 0
        END AS escalation_success_pct,
        ios.row_lock_count,
        ios.row_lock_wait_count,
        ios.row_lock_wait_in_ms AS row_lock_wait_ms,
        ios.page_lock_count,
        ios.page_lock_wait_count,
        ios.page_lock_wait_in_ms AS page_lock_wait_ms,
        CASE
            WHEN ios.row_lock_count > 0
                THEN CAST(100.0 * ios.row_lock_wait_count / ios.row_lock_count AS DECIMAL(5,2))
            ELSE 0
        END AS row_lock_contention_pct
    FROM sys.dm_db_index_operational_stats(DB_ID(), NULL, NULL, NULL) ios
    INNER JOIN sys.indexes i
        ON ios.object_id = i.object_id
       AND ios.index_id = i.index_id
    WHERE ios.index_lock_promotion_attempt_count > 0
       OR ios.row_lock_wait_count > 0
       OR ios.page_lock_wait_count > 0
    ORDER BY ios.index_lock_promotion_attempt_count DESC;';

    EXEC sys.sp_executesql @sql;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_lock_escalation_config_sp
    @database_name SYSNAME = NULL
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_lock_escalation_config_sp
    Objetivo      : Revisar la configuración de escalamiento de locks por tabla.
    Uso           : Evaluar políticas de lock escalation en tablas de usuario.
    
    Salida        :
    - Esquema
    - Tabla
    - Política actual
    - Cantidad de filas
    - Recomendación
    
    Requisitos    :
    - Permisos de lectura sobre metadata de la base evaluada
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Acepta parámetro opcional @database_name.
    - No modifica datos.
    - Ayuda a detectar tablas grandes con política TABLE.
    
    ******************************************************************************/
    

    DECLARE @db SYSNAME = ISNULL(@database_name, DB_NAME());
    DECLARE @sql NVARCHAR(MAX);

    SET @sql = N'
    USE ' + QUOTENAME(@db) + N';

    SELECT
        ''LOCK_ESCALATION_CONFIG'' AS toolkit_section,
        GETDATE() AS captured_at,
        SCHEMA_NAME(t.schema_id) AS schema_name,
        t.name AS table_name,
        t.lock_escalation_desc AS current_policy,
        p.rows AS row_count,
        CASE
            WHEN p.rows > 1000000 AND t.lock_escalation_desc = ''TABLE''
                THEN ''CONSIDERAR: LOCK_ESCALATION = AUTO si esta particionada''
            WHEN p.rows > 5000000 AND t.lock_escalation_desc = ''TABLE''
                THEN ''REVISAR: Tabla grande con escalamiento a TABLE puede bloquear mucho''
            ELSE ''OK''
        END AS recommendation
    FROM sys.tables t
    INNER JOIN sys.partitions p
        ON t.object_id = p.object_id
       AND p.index_id IN (0, 1)
    WHERE t.is_ms_shipped = 0
    ORDER BY p.rows DESC;';

    EXEC sys.sp_executesql @sql;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_config_concurrencia_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_config_concurrencia_sp
    Objetivo      : Revisar parámetros de servidor relacionados con concurrencia y bloqueos.
    Uso           : Validar configuración de blocked process threshold y locks.
    
    Salida        :
    - Parámetro
    - Valor configurado
    - Valor en uso
    - Recomendación
    
    Requisitos    :
    - VIEW SERVER STATE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - No modifica datos.
    - No cambia configuración.
    - Sirve como revisión de estado.
    
    ******************************************************************************/
    

    SELECT
        'CONFIG_CONCURRENCIA' AS toolkit_section,
        GETDATE() AS captured_at,
        name AS parameter_name,
        value AS configured_value,
        value_in_use AS running_value,
        CASE name
            WHEN 'blocked process threshold (s)' THEN
                CASE
                    WHEN CAST(value_in_use AS INT) = 0 THEN 'DESACTIVADO: SQL Server no genera reportes automaticos de bloqueos largos.'
                    WHEN CAST(value_in_use AS INT) BETWEEN 5 AND 15 THEN 'OK: util para capturar bloqueos relevantes.'
                    ELSE 'REVISAR: validar si el umbral es adecuado para el ambiente.'
                END
            WHEN 'locks' THEN 'OK: mantener en 0. SQL Server administra dinamicamente la memoria de locks.'
            ELSE 'N/A'
        END AS recommendation
    FROM sys.configurations
    WHERE name IN ('blocked process threshold (s)', 'locks')
    ORDER BY name;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_isolation_config_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_isolation_config_sp
    Objetivo      : Revisar configuración de RCSI y Snapshot por base de datos.
    Uso           : Evaluar si las lecturas reducen bloqueos mediante row versioning.
    
    Salida        :
    - Base de datos
    - RCSI enabled
    - Snapshot state
    - Recomendación
    - Nota cloud
    
    Requisitos    :
    - Permisos de lectura sobre sys.databases
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - No modifica datos.
    - Evalúa bases de usuario.
    - Útil para análisis de concurrencia lectura/escritura.
    
    ******************************************************************************/
    

    SELECT
        'ISOLATION_CONFIG' AS toolkit_section,
        GETDATE() AS captured_at,
        name AS database_name,
        is_read_committed_snapshot_on AS rcsi_enabled,
        snapshot_isolation_state_desc AS snapshot_state,
        CASE
            WHEN is_read_committed_snapshot_on = 1 THEN 'OK: Lecturas usan row versioning.'
            ELSE 'REVISAR: Sin RCSI, cada SELECT toma S lock que puede colisionar con X lock.'
        END AS recommendation,
        CASE
            WHEN is_read_committed_snapshot_on = 0 THEN 'CLOUD: Azure SQL DB tiene RCSI ON por defecto.'
            ELSE ''
        END AS cloud_migration_note
    FROM sys.databases
    WHERE database_id > 4
    ORDER BY name;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_permisos_diagnostico_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_permisos_diagnostico_sp
    Objetivo      : Listar permisos de servidor relacionados con diagnóstico y acciones sobre sesiones.
    Uso           : Auditar quién puede ver estado del servidor o finalizar conexiones.
    
    Salida        :
    - Principal
    - Tipo
    - Permiso
    - Estado
    - Nivel de riesgo
    
    Requisitos    :
    - Permisos para consultar metadata de seguridad del servidor
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - No modifica datos.
    - Ayuda a aplicar mínimo privilegio.
    - Incluye permisos críticos como CONTROL SERVER.
    
    ******************************************************************************/
    

    SELECT
        'PERMISOS_DIAGNOSTICO' AS toolkit_section,
        GETDATE() AS captured_at,
        pr.name AS principal_name,
        pr.type_desc AS principal_type,
        pe.permission_name,
        pe.state_desc AS permission_state,
        CASE pe.permission_name
            WHEN 'VIEW SERVER STATE' THEN 'BAJO: Solo lectura de DMVs.'
            WHEN 'VIEW SERVER PERFORMANCE STATE' THEN 'BAJO: Lectura de estado/performance.'
            WHEN 'ALTER ANY CONNECTION' THEN 'ALTO: Puede hacer KILL.'
            WHEN 'CONTROL SERVER' THEN 'CRITICO: Acceso total.'
            ELSE 'MEDIO'
        END AS risk_level
    FROM sys.server_permissions pe
    INNER JOIN sys.server_principals pr ON pe.grantee_principal_id = pr.principal_id
    WHERE pe.permission_name IN (
        'VIEW SERVER STATE',
        'ALTER ANY CONNECTION',
        'CONTROL SERVER',
        'VIEW SERVER PERFORMANCE STATE'
    )
    AND pr.name NOT IN ('sa', 'public')
    AND pr.is_disabled = 0
    ORDER BY pe.permission_name, pr.name;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_xe_create_blocking_monitor_sp
    @blocked_process_threshold_sec INT = 30,
    @max_file_size_mb INT = 50,
    @max_rollover_files INT = 5
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_xe_create_blocking_monitor_sp
    Objetivo      : Crear e iniciar una sesión Extended Events persistente para bloqueos, deadlocks y lock escalation.
    Uso           : Activar monitoreo continuo de eventos de concurrencia.
    
    Salida        :
    - error_proceso
    - respuesta
    
    Requisitos    :
    - Permisos para ALTER SETTINGS y administrar Extended Events
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Modifica configuración de blocked process threshold.
    - Crea una sesión XE en el servidor.
    - Debe ejecutarse como parte de instalación/configuración.
    
    ******************************************************************************/
    

    EXEC sp_configure 'show advanced options', 1;
    RECONFIGURE;

    EXEC sp_configure 'blocked process threshold (s)', @blocked_process_threshold_sec;
    RECONFIGURE;

    IF EXISTS (SELECT 1 FROM sys.server_event_sessions WHERE name = 'DBA_Blocking_Monitor')
        DROP EVENT SESSION DBA_Blocking_Monitor ON SERVER;

    DECLARE @sql NVARCHAR(MAX);

    SET @sql = N'
    CREATE EVENT SESSION DBA_Blocking_Monitor ON SERVER

    ADD EVENT sqlserver.blocked_process_report
    (
        ACTION
        (
            sqlserver.session_id,
            sqlserver.database_name,
            sqlserver.client_hostname,
            sqlserver.client_app_name,
            sqlserver.username
        )
    ),

    ADD EVENT sqlserver.xml_deadlock_report
    (
        ACTION
        (
            sqlserver.session_id,
            sqlserver.database_name
        )
    ),

    ADD EVENT sqlserver.lock_escalation
    (
        ACTION
        (
            sqlserver.session_id,
            sqlserver.database_name,
            sqlserver.sql_text,
            sqlserver.username
        )
    )

    ADD TARGET package0.event_file
    (
        SET filename = N''DBA_Blocking_Monitor'',
            max_file_size = ' + CAST(@max_file_size_mb AS NVARCHAR(20)) + N',
            max_rollover_files = ' + CAST(@max_rollover_files AS NVARCHAR(20)) + N'
    )

    WITH
    (
        MAX_MEMORY = 4096 KB,
        EVENT_RETENTION_MODE = ALLOW_SINGLE_EVENT_LOSS,
        MAX_DISPATCH_LATENCY = 15 SECONDS,
        STARTUP_STATE = ON
    );';

    EXEC sys.sp_executesql @sql;

    ALTER EVENT SESSION DBA_Blocking_Monitor ON SERVER STATE = START;

    SELECT
        NULL AS error_proceso,
        CONCAT('DBA_Blocking_Monitor creado e iniciado. Threshold=', @blocked_process_threshold_sec, ' segundos.') AS respuesta;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_xe_stop_blocking_monitor_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_xe_stop_blocking_monitor_sp
    Objetivo      : Detener la sesión Extended Events del toolkit.
    Uso           : Suspender temporalmente el monitoreo continuo.
    
    Salida        :
    - error_proceso
    - respuesta
    
    Requisitos    :
    - Permisos para administrar Extended Events
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Modifica el estado de la sesión XE.
    - No elimina archivos capturados.
    - No elimina la sesión.
    
    ******************************************************************************/
    

    IF EXISTS (SELECT 1 FROM sys.dm_xe_sessions WHERE name = 'DBA_Blocking_Monitor')
    BEGIN
        ALTER EVENT SESSION DBA_Blocking_Monitor ON SERVER STATE = STOP;
        SELECT NULL AS error_proceso, 'DBA_Blocking_Monitor detenido.' AS respuesta;
        RETURN;
    END

    SELECT 'XE no activo' AS error_proceso, 'DBA_Blocking_Monitor no esta activo.' AS respuesta;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_xe_drop_blocking_monitor_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_xe_drop_blocking_monitor_sp
    Objetivo      : Eliminar la sesión Extended Events del toolkit.
    Uso           : Desinstalar o limpiar el monitor persistente de bloqueos.
    
    Salida        :
    - error_proceso
    - respuesta
    
    Requisitos    :
    - Permisos para administrar Extended Events
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Detiene y elimina la sesión XE si existe.
    - No elimina automáticamente archivos físicos .xel.
    - Acción administrativa.
    
    ******************************************************************************/
    

    IF EXISTS (SELECT 1 FROM sys.server_event_sessions WHERE name = 'DBA_Blocking_Monitor')
    BEGIN
        IF EXISTS (SELECT 1 FROM sys.dm_xe_sessions WHERE name = 'DBA_Blocking_Monitor')
            ALTER EVENT SESSION DBA_Blocking_Monitor ON SERVER STATE = STOP;

        DROP EVENT SESSION DBA_Blocking_Monitor ON SERVER;

        SELECT NULL AS error_proceso, 'DBA_Blocking_Monitor eliminado.' AS respuesta;
        RETURN;
    END

    SELECT 'XE no existe' AS error_proceso, 'DBA_Blocking_Monitor no existe.' AS respuesta;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_eventos_capturados_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_eventos_capturados_sp
    Objetivo      : Leer eventos capturados por la sesión DBA_Blocking_Monitor.
    Uso           : Revisar evidencia de bloqueos, deadlocks y lock escalation capturados por XE.
    
    Salida        :
    - Tipo de evento
    - Fecha/hora
    - Base de datos
    - Usuario
    - Host
    - Aplicación
    
    Requisitos    :
    - VIEW SERVER STATE
    - Permiso de lectura sobre archivos XE
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Lee archivos .xel del monitor.
    - No modifica datos.
    - Útil para post-incidente.
    
    ******************************************************************************/
    

    SELECT
        'EVENTOS_CAPTURADOS' AS toolkit_section,
        GETDATE() AS captured_at,
        event_data.value('(event/@name)[1]', 'VARCHAR(50)') AS event_type,
        event_data.value('(event/@timestamp)[1]', 'DATETIME2') AS event_time,
        event_data.value('(event/action[@name="database_name"]/value)[1]', 'NVARCHAR(128)') AS database_name,
        event_data.value('(event/action[@name="username"]/value)[1]', 'NVARCHAR(128)') AS username,
        event_data.value('(event/action[@name="client_hostname"]/value)[1]', 'NVARCHAR(128)') AS client_host,
        event_data.value('(event/action[@name="client_app_name"]/value)[1]', 'NVARCHAR(256)') AS client_app
    FROM (
        SELECT CAST(event_data AS XML) AS event_data
        FROM sys.fn_xe_file_target_read_file('DBA_Blocking_Monitor*.xel', NULL, NULL, NULL)
    ) AS data
    ORDER BY event_time DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_log_incident_sp
    @incident_type VARCHAR(50),
    @duration_sec INT = NULL,
    @sessions_affected INT = NULL,
    @root_cause NVARCHAR(MAX) = NULL,
    @resolution NVARCHAR(MAX) = NULL,
    @business_impact NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_log_incident_sp
    Objetivo      : Registrar manualmente un incidente de concurrencia en la bitácora del toolkit.
    Uso           : Documentar bloqueos, deadlocks, lock escalation o transacciones largas.
    
    Salida        :
    - error_proceso
    - respuesta
    
    Requisitos    :
    - Permiso INSERT sobre toolkit_incident_log o EXECUTE sobre este procedimiento
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Inserta datos en tabla interna del toolkit.
    - No toca bases de negocio.
    - Alimenta análisis futuro de tendencias.
    
    ******************************************************************************/
    

    INSERT INTO dbo.toolkit_incident_log
        (incident_type, duration_sec, sessions_affected, root_cause, resolution, business_impact)
    VALUES
        (@incident_type, @duration_sec, @sessions_affected, @root_cause, @resolution, @business_impact);

    SELECT
        NULL AS error_proceso,
        CONCAT('Incidente registrado: ', @incident_type) AS respuesta;
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_kill_session_audited_sp
(
    @session_id       INT,
    @reason           NVARCHAR(500),
    @root_cause       NVARCHAR(MAX) = NULL,
    @business_impact  NVARCHAR(500) = NULL,
    @force            BIT = 0
)
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_kill_session_audited_sp
    Objetivo      : Finalizar una sesión de forma controlada, auditada y documentada.
    Uso           : Acción operativa ante una sesión bloqueadora validada.
    
    Salida        :
    - error_proceso
    - respuesta
    
    Requisitos    :
    - Permiso para ejecutar KILL o diseño con permisos delegados
    - Permiso EXECUTE sobre el procedimiento
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Modifica el estado de una sesión.
    - Registra auditoría e incidente.
    - Valida sesión inexistente, sesión de sistema y bloqueo antes de actuar.
    
    ******************************************************************************/
    

    DECLARE @login NVARCHAR(128);
    DECLARE @host NVARCHAR(128);
    DECLARE @program NVARCHAR(256);
    DECLARE @is_user_process BIT;
    DECLARE @is_blocking BIT = 0;
    DECLARE @sessions_affected INT = 0;
    DECLARE @sql NVARCHAR(100);

    SELECT
        @login = login_name,
        @host = host_name,
        @program = program_name,
        @is_user_process = is_user_process
    FROM sys.dm_exec_sessions
    WHERE session_id = @session_id;

    IF @login IS NULL
    BEGIN
        SELECT 'Sesion no existe' AS error_proceso, CONCAT('No se encontro la sesion ', @session_id) AS respuesta;
        RETURN;
    END;

    IF @is_user_process = 0
    BEGIN
        SELECT 'Sesion de sistema' AS error_proceso, CONCAT('La sesion ', @session_id, ' pertenece al motor y no puede finalizarse.') AS respuesta;
        RETURN;
    END;

    SELECT @sessions_affected = COUNT(*)
    FROM sys.dm_exec_requests
    WHERE blocking_session_id = @session_id;

    IF @sessions_affected > 0
        SET @is_blocking = 1;

    IF @is_blocking = 0 AND @force = 0
    BEGIN
        SELECT 'Sesion no bloquea' AS error_proceso, CONCAT('La sesion ', @session_id, ' no esta bloqueando. Use @force = 1 para forzar.') AS respuesta;
        RETURN;
    END;

    BEGIN TRY
        SET @sql = CONCAT('KILL ', @session_id);
        EXEC (@sql);

        INSERT INTO dbo.toolkit_audit_log
        (
            action_type,
            session_id,
            action_detail,
            severity,
            dimension
        )
        VALUES
        (
            'KILL_SESSION',
            @session_id,
            CONCAT('Login=', @login, ' | Host=', @host, ' | Program=', @program, ' | Blocking=', @is_blocking, ' | Reason=', @reason),
            CASE WHEN @is_blocking = 1 THEN 'WARNING' ELSE 'INFO' END,
            'SEG'
        );

        INSERT INTO dbo.toolkit_incident_log
        (
            incident_type,
            duration_sec,
            sessions_affected,
            root_cause,
            resolution,
            business_impact
        )
        VALUES
        (
            'BLOCKING',
            NULL,
            @sessions_affected,
            @root_cause,
            CONCAT('KILL Session ', @session_id, ' ejecutado mediante CBACC_kill_session_audited_sp'),
            @business_impact
        );

        SELECT NULL AS error_proceso, CONCAT('Sesion ', @session_id, ' terminada correctamente.') AS respuesta;
    END TRY
    BEGIN CATCH
        INSERT INTO dbo.toolkit_audit_log
        (
            action_type,
            session_id,
            action_detail,
            severity,
            dimension
        )
        VALUES
        (
            'KILL_ERROR',
            @session_id,
            ERROR_MESSAGE(),
            'ERROR',
            'SEG'
        );

        SELECT ERROR_MESSAGE() AS error_proceso, CONCAT('No fue posible terminar la sesion ', @session_id) AS respuesta;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE dbo.CBACC_resumen_ejecutivo_sp
AS
BEGIN
    SET NOCOUNT ON;

    /******************************************************************************
    Concurrency Blocking Toolkit (CBACC)
    
    Procedimiento : dbo.CBACC_resumen_ejecutivo_sp
    Objetivo      : Mostrar un resumen ejecutivo del estado de concurrencia del servidor.
    Uso           : Primera consulta de revisión para DBA, dashboard, API o cliente externo.
    
    Salida        :
    - Métricas de bloqueos
    - Transacciones abiertas
    - Sesiones dormidas con transacción
    - Top wait
    - Memoria de locks
    - RCSI
    - XE
    - Incidentes del día
    
    Requisitos    :
    - VIEW SERVER STATE
    - Acceso a tablas internas del toolkit
    
    Validacion    : C13 | Carlos Roberto
    
    Notas:
    - Consulta de visión general.
    - No modifica datos.
    - Diseñada para consumo por dashboard o API.
    
    ******************************************************************************/
    

    SELECT
        'RESUMEN_EJECUTIVO' AS toolkit_section,
        'TEC' AS dimension,
        GETDATE() AS captured_at,
        'bloqueos_activos' AS metric_name,
        CAST(COUNT(*) AS VARCHAR(50)) AS metric_value,
        'Sesiones bloqueadas ahora mismo' AS metric_description
    FROM sys.dm_exec_requests
    WHERE blocking_session_id <> 0

    UNION ALL

    SELECT
        'RESUMEN_EJECUTIVO',
        'TEC',
        GETDATE(),
        'transacciones_abiertas_usuario',
        CAST(COUNT(*) AS VARCHAR(50)),
        'Transacciones activas de usuario'
    FROM sys.dm_tran_active_transactions tat
    INNER JOIN sys.dm_tran_session_transactions tst ON tat.transaction_id = tst.transaction_id
    INNER JOIN sys.dm_exec_sessions s ON tst.session_id = s.session_id
    WHERE s.session_id >= 50
      AND tat.transaction_type <> 3

    UNION ALL

    SELECT
        'RESUMEN_EJECUTIVO',
        'GRC',
        GETDATE(),
        'sleeping_con_tran_abierta',
        CAST(COUNT(*) AS VARCHAR(50)),
        'Sesiones dormidas con transaccion abierta'
    FROM sys.dm_exec_sessions s
    WHERE s.session_id >= 50
      AND s.status = 'sleeping'
      AND EXISTS (
            SELECT 1
            FROM sys.dm_tran_session_transactions tst
            WHERE tst.session_id = s.session_id
        )

    UNION ALL

    SELECT
        'RESUMEN_EJECUTIVO',
        'TEC',
        GETDATE(),
        'top_wait_type',
        x.wait_type,
        CONCAT(
            'Espera dominante - componente: ',
            CASE
                WHEN x.wait_type LIKE 'LCK%' THEN 'Lock Manager'
                WHEN x.wait_type LIKE 'PAGEIOLATCH%' THEN 'Buffer Pool / Storage'
                WHEN x.wait_type LIKE 'PAGELATCH%' THEN 'Buffer Pool'
                WHEN x.wait_type LIKE 'CXPACKET%' THEN 'Query Processor'
                WHEN x.wait_type = 'SOS_SCHEDULER_YIELD' THEN 'SQLOS Scheduler'
                ELSE 'Varios'
            END
        )
    FROM
    (
        SELECT TOP (1) wait_type
        FROM sys.dm_os_wait_stats
        WHERE wait_type NOT IN (
            'CLR_SEMAPHORE','LAZYWRITER_SLEEP','RESOURCE_QUEUE',
            'SQLTRACE_BUFFER_FLUSH','SLEEP_TASK','SLEEP_SYSTEMTASK',
            'WAITFOR','LOGMGR_QUEUE','CHECKPOINT_QUEUE',
            'REQUEST_FOR_DEADLOCK_SEARCH','XE_TIMER_EVENT',
            'XE_DISPATCH_QUEUE','FT_IFTS_SCHEDULER_IDLE_WAIT',
            'BROKER_TO_FLUSH','BROKER_TASK_STOP','CLR_MANUAL_EVENT',
            'CLR_AUTO_EVENT','DISPATCHER_QUEUE_SEMAPHORE',
            'TRACEWRITE','XE_LIVE_TARGET_TVF','BROKER_EVENTHANDLER',
            'DIRTY_PAGE_POLL','SP_SERVER_DIAGNOSTICS_SLEEP',
            'QDS_PERSIST_TASK_MAIN_LOOP_SLEEP','QDS_ASYNC_QUEUE',
            'QDS_CLEANUP_STALE_QUERIES_TASK_MAIN_LOOP_SLEEP',
            'HADR_WORK_QUEUE','HADR_LOGCAPTURE_WAIT',
            'HADR_NOTIFICATION_DEQUEUE','HADR_TIMER_TASK',
            'SQLTRACE_INCREMENTAL_FLUSH_SLEEP','XE_FILE_TARGET_TVF',
            'WAIT_XTP_OFFLINE_CKPT_NEW_LOG',
            'PWAIT_ALL_COMPONENTS_INITIALIZED',
            'QDS_SHUTDOWN_QUEUE',
            'REDO_THREAD_PENDING_WORK',
            'LOGMGR_FLUSH_WAIT'
        )
        AND wait_time_ms > 0
        ORDER BY wait_time_ms DESC
    ) x

    UNION ALL

    SELECT
        'RESUMEN_EJECUTIVO',
        'TEC',
        GETDATE(),
        'lock_memory_mb',
        CAST(ISNULL(SUM(pages_kb) / 1024, 0) AS VARCHAR(50)),
        'Memoria usada por Lock Manager'
    FROM sys.dm_os_memory_clerks
    WHERE type LIKE '%LOCK%'

    UNION ALL

    SELECT
        'RESUMEN_EJECUTIVO',
        'TEC',
        GETDATE(),
        'max_wait_activo_ms',
        CAST(ISNULL(MAX(wt.wait_duration_ms), 0) AS VARCHAR(50)),
        'Mayor tiempo de espera activo ahora'
    FROM sys.dm_os_waiting_tasks wt
    WHERE wt.session_id >= 50

    UNION ALL

    SELECT
        'RESUMEN_EJECUTIVO',
        'ARQ,CLD',
        GETDATE(),
        'bases_sin_rcsi',
        CAST(COUNT(*) AS VARCHAR(50)),
        'Bases sin RCSI'
    FROM sys.databases
    WHERE database_id > 4
      AND is_read_committed_snapshot_on = 0

    UNION ALL

    SELECT
        'RESUMEN_EJECUTIVO',
        'TEC',
        GETDATE(),
        'xe_blocking_monitor',
        CASE WHEN EXISTS (SELECT 1 FROM sys.dm_xe_sessions WHERE name = 'DBA_Blocking_Monitor') THEN 'ACTIVO' ELSE 'INACTIVO' END,
        'Extended Events de monitoreo continuo de bloqueos'

    UNION ALL

    SELECT
        'RESUMEN_EJECUTIVO',
        'GRC',
        GETDATE(),
        'incidentes_documentados_hoy',
        CAST(COUNT(*) AS VARCHAR(50)),
        'Incidentes registrados hoy en toolkit_incident_log'
    FROM CBACC.dbo.toolkit_incident_log
    WHERE CAST(created_at AS DATE) = CAST(GETDATE() AS DATE);
END
GO

SELECT
    'CBACC_INSTALL_COMPLETE' AS toolkit_section,
    GETDATE() AS captured_at,
    'Stored procedures creados correctamente en base CBACC' AS respuesta;
GO
