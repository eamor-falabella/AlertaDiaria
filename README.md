# AlertaDiaria

## Consultar BigQuery desde Excel

El script [BigQuery.pq](excel/BigQuery.pq) ejecuta una consulta GoogleSQL desde Power Query y carga el resultado como tabla en Excel de escritorio para Windows.

1. Instala el controlador Simba ODBC para BigQuery de 32 o 64 bits, según la arquitectura de Excel. [Descarga de Google Cloud](https://docs.cloud.google.com/bigquery/docs/reference/odbc-jdbc-drivers)
2. En el **Administrador de orígenes de datos ODBC** de Windows, crea un **DSN de usuario** llamado `BigQuery`. Selecciona el proyecto de ejecución en **Catalog (Project)**, elige **Standard SQL** en **Advanced Options** y usa **User Authentication → Sign In** para iniciar sesión con tu cuenta de Google. Pulsa **Test** para comprobar la conexión. [Configuración del DSN](https://documentation.insightsoftware.com/simba-google-bigquery-odbc-data-connector-for-windows/content/odbc/bq/windows/dsn-bigquery.htm)
3. En Excel, ve a **Datos → Obtener datos → De otros orígenes → Consulta en blanco**. Abre el **Editor avanzado**, pega el contenido de `BigQuery.pq` y pulsa **Listo**. Si Excel pide el tipo de autenticación, elige **Predeterminado o personalizado** para usar la configuración del DSN. [Conector ODBC de Power Query](https://learn.microsoft.com/es-es/power-query/connectors/odbc)
4. Pulsa **Cerrar y cargar**. La consulta de prueba devuelve una fila con `1` en la columna `prueba`.

Para consultar tus tablas, sustituye el valor de `ConsultaSQL` por tu `SELECT`. Si el SQL incluye comillas dobles, escríbelas como `""` dentro del texto de Power Query. Usa `#(lf)` para introducir saltos de línea si los necesitas. El acceso requiere permiso para crear jobs en el proyecto de ejecución y para leer las tablas o vistas consultadas. [Permisos de BigQuery](https://docs.cloud.google.com/bigquery/docs/running-queries#required_permissions)

En Excel, **Datos → Actualizar todo** vuelve a ejecutar la consulta y reemplaza los resultados de la tabla. El DSN gestiona el inicio de sesión fuera del libro y del script.
