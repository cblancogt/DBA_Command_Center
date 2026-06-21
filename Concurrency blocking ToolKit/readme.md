# Concurrency Blocking Toolkit (CBT)

En una base de datos crítica, un bloqueo es mas que un evento técnico. Es una interrupción operativa que puede detener usuarios, procesos, aplicaciones, ventas, conciliaciones, cierres, integraciones y decisiones de negocio.

El problema es no saber rápidamente quién lo provoca, a quién afecta, cuánto tiempo lleva ocurriendo, qué recurso está en disputa, qué evidencia queda registrada y qué acción controlada puede ejecutarse sin improvisar.

El **Concurrency Blocking Toolkit (CBT)** convierte el diagnóstico de concurrencia en SQL Server en un proceso estándar, ejecutable, auditable y consumible.

## ¿Qué es CBT?

**Concurrency Blocking Toolkit** es un conjunto de stored procedures para SQL Server diseñado para diagnosticar, monitorear, documentar y responder a problemas de concurrencia.

Su objetivo es entregar una base técnica propia, entendible y extensible para operar incidentes de bloqueo con criterio profesional.

## ¿Para qué sirve?

CBT sirve para responder preguntas concretas durante una revisión o incidente:

- ¿Hay bloqueos activos ahora mismo?
- ¿Quién es la cabeza de la cadena de bloqueo?
- ¿Qué sesión está esperando y por qué?
- ¿Qué locks tiene una sesión?
- ¿Existen transacciones abiertas o dormidas?
- ¿Qué waits dominan el servidor?
- ¿Hay deadlocks registrados?
- ¿Se está produciendo lock escalation?
- ¿Está habilitada la detección automática de bloqueos?
- ¿Qué bases tienen RCSI activado o desactivado?
- ¿Quién tiene permisos para diagnosticar o actuar?
- ¿Qué evidencia queda para auditoría?

---

## 1. Instalación

Ejecutar el archivo:

```sql
CBT_StoredProcedures.sql
```

Este script crea:

- Base utilitaria `CBT`, si no existe.
- Tablas internas:
  - `CBT.dbo.toolkit_audit_log`
  - `CBT.dbo.toolkit_incident_log`
- Stored Procedures del toolkit con convención:
  - `cbt_<nombre>_sp`


## 2. Revisión rápida

```sql
USE CBT;
GO

EXEC dbo.cbt_resumen_ejecutivo_sp;
```

## 3. Diagnóstico de bloqueos

```sql
EXEC dbo.cbt_cabeza_bloqueo_sp;
EXEC dbo.cbt_bloqueos_activos_sp;
EXEC dbo.cbt_locks_por_sesion_sp;
```

Para una sesión específica:

```sql
EXEC dbo.cbt_locks_por_sesion_sp @target_session_id = 52;
```

## 4. Lock Manager y memoria

```sql
EXEC dbo.cbt_lock_manager_anatomy_sp;
EXEC dbo.cbt_lock_memory_sp;
EXEC dbo.cbt_latch_stats_sp;
```

## 5. Waits

Histórico acumulado:

```sql
EXEC dbo.cbt_top_waits_sp;
```

Activo ahora mismo:

```sql
EXEC dbo.cbt_waits_ahora_sp;
```

## 6. Transacciones abiertas

```sql
EXEC dbo.cbt_transacciones_abiertas_sp;
```

## 7. Deadlocks

```sql
EXEC dbo.cbt_deadlocks_memoria_sp;
EXEC dbo.cbt_deadlocks_archivo_sp;
```

## 8. Lock escalation

Para la base actual:

```sql
EXEC dbo.cbt_lock_escalation_sp;
EXEC dbo.cbt_lock_escalation_config_sp;
```

Para una base específica:

```sql
EXEC dbo.cbt_lock_escalation_sp @database_name = 'NombreBase';
EXEC dbo.cbt_lock_escalation_config_sp @database_name = 'NombreBase';
```

## 9. Configuración y seguridad

```sql
EXEC dbo.cbt_config_concurrencia_sp;
EXEC dbo.cbt_isolation_config_sp;
EXEC dbo.cbt_permisos_diagnostico_sp;
```

## 10. Extended Events

Crear monitor persistente con threshold de 30 segundos:

```sql
EXEC dbo.cbt_xe_create_blocking_monitor_sp
    @blocked_process_threshold_sec = 30,
    @max_file_size_mb = 50,
    @max_rollover_files = 5;
```

Leer eventos:

```sql
EXEC dbo.cbt_eventos_capturados_sp;
```

Detener monitor:

```sql
EXEC dbo.cbt_xe_stop_blocking_monitor_sp;
```

Eliminar monitor:

```sql
EXEC dbo.cbt_xe_drop_blocking_monitor_sp;
```

## 11. Acción auditada: matar sesión

Primero identificar bloqueador:

```sql
EXEC dbo.cbt_cabeza_bloqueo_sp;
```

Luego ejecutar:

```sql
EXEC dbo.cbt_kill_session_audited_sp
    @session_id = 52,
    @reason = 'Bloqueo critico',
    @root_cause = 'Transaccion sin COMMIT',
    @business_impact = 'Usuarios detenidos por bloqueo';
```

Forzar si no está bloqueando:

```sql
EXEC dbo.cbt_kill_session_audited_sp
    @session_id = 52,
    @reason = 'Prueba controlada',
    @force = 1;
```

El procedimiento devuelve siempre:

```text
error_proceso | respuesta
```

## 12. Registrar incidente manual

```sql
EXEC dbo.cbt_log_incident_sp
    @incident_type = 'BLOCKING',
    @duration_sec = 120,
    @sessions_affected = 5,
    @root_cause = 'Transaccion abierta',
    @resolution = 'Rollback/Kill controlado',
    @business_impact = 'Operacion afectada';
```

## 13. Permisos mínimos sugeridos

Para ejecutar diagnósticos:

```sql
GRANT VIEW SERVER STATE TO [login_o_rol];
GRANT EXECUTE ON DATABASE::CBT TO [login_o_rol];
```

Para ejecutar KILL mediante el procedimiento auditado, el usuario que lo ejecute debe tener permisos suficientes o se debe implementar firma con certificado en una versión avanzada.

## 14. Orden recomendado en incidente real

```sql
EXEC dbo.cbt_resumen_ejecutivo_sp;
EXEC dbo.cbt_cabeza_bloqueo_sp;
EXEC dbo.cbt_bloqueos_activos_sp;
EXEC dbo.cbt_locks_por_sesion_sp @target_session_id = <session_id>;
EXEC dbo.cbt_transacciones_abiertas_sp;
EXEC dbo.cbt_waits_ahora_sp;
EXEC dbo.cbt_resumen_ejecutivo_sp;
```

Si procede:

```sql
EXEC dbo.cbt_kill_session_audited_sp
    @session_id = <session_id>,
    @reason = 'Bloqueo critico validado',
    @root_cause = 'Pendiente documentar',
    @business_impact = 'Pendiente cuantificar';
```
---
<div align="center">

**Carlos Blanco** · Data Base Administration & Data Architecture | GRC

[![GitHub](https://img.shields.io/badge/GitHub-cblancogt-181717?logo=github)](https://github.com/cblancogt)

*Concurrency Blocking Toolkit (CBT)*

</div>