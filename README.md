# AlertaDiaria

## Consultar BigQuery desde Excel

El script [BigQuery.pq](excel/BigQuery.pq) ejecuta una consulta GoogleSQL desde Power Query y carga el resultado como tabla en Excel de escritorio para Windows.

1. Instala el controlador Simba ODBC para BigQuery de 32 o 64 bits, según la arquitectura de Excel. [Descarga de Google Cloud](https://docs.cloud.google.com/bigquery/docs/reference/odbc-jdbc-drivers)
2. En el **Administrador de orígenes de datos ODBC** de Windows, crea un **DSN de usuario** llamado `BigQuery`. Selecciona el proyecto de ejecución en **Catalog (Project)**, elige **Standard SQL** en **Advanced Options** y usa **User Authentication → Sign In** para iniciar sesión con tu cuenta de Google. Pulsa **Test** para comprobar la conexión. [Configuración del DSN](https://documentation.insightsoftware.com/simba-google-bigquery-odbc-data-connector-for-windows/content/odbc/bq/windows/dsn-bigquery.htm)
3. En Excel, ve a **Datos → Obtener datos → De otros orígenes → Consulta en blanco**. Abre el **Editor avanzado**, pega el contenido de `BigQuery.pq` y pulsa **Listo**. Si Excel pide el tipo de autenticación, elige **Predeterminado o personalizado** para usar la configuración del DSN. [Conector ODBC de Power Query](https://learn.microsoft.com/es-es/power-query/connectors/odbc)
4. Pulsa **Cerrar y cargar**. La consulta de prueba devuelve una fila con `1` en la columna `prueba`.

Para consultar tus tablas, sustituye el valor de `ConsultaSQL` por tu `SELECT`. Si el SQL incluye comillas dobles, escríbelas como `""` dentro del texto de Power Query. Usa `#(lf)` para introducir saltos de línea si los necesitas. El acceso requiere permiso para crear jobs en el proyecto de ejecución y para leer las tablas o vistas consultadas. [Permisos de BigQuery](https://docs.cloud.google.com/bigquery/docs/running-queries#required_permissions)

En Excel, **Datos → Actualizar todo** vuelve a ejecutar la consulta y reemplaza los resultados de la tabla. El DSN gestiona el inicio de sesión fuera del libro y del script.

## Refrescar el libro y generar un CSV diario

[Actualizar-Extracto.ps1](excel/Actualizar-Extracto.ps1) refresca la tabla de Power Query, guarda el libro y genera `AAAA-MM-DD.csv` en la carpeta indicada. Si el refresco falla, conserva el extracto anterior. Usa el equipo Windows y el usuario con los que ya probaste el DSN `BigQuery` en Excel.

Con el libro cerrado, prueba el comando con tus rutas y el nombre que aparece en **Diseño de tabla → Nombre de la tabla**. Puedes omitir `-Columnas` para exportar la tabla completa o indicar las columnas del extracto.

También puedes usar `-Hoja` con el nombre de la pestaña. Si la hoja contiene varias tablas conectadas a consultas, usa `-Tabla` para escoger cuál debe exportarse.

```powershell
powershell.exe -NoProfile -File "C:\AlertaDiaria\excel\Actualizar-Extracto.ps1" -Libro "C:\Datos\AlertaDiaria.xlsx" -Tabla "Tabla1" -CarpetaSalida "C:\Datos\Extractos"
```

Tras verificar el CSV, usa el mismo comando en una tarea diaria del Programador de tareas con **Ejecutar solo cuando el usuario haya iniciado sesión**. Mantén el equipo encendido y usa la cuenta de Windows con la que configuraste el DSN. Configura la tarea para que ignore una nueva ejecución mientras otra siga activa. [Tipo de inicio de sesión interactivo](https://learn.microsoft.com/es-es/windows/win32/taskschd/taskschedulerschema-logontype-simpletype)

## Enviar el extracto a GitHub y ejecutar Copilot

[Publicar-Extracto.ps1](excel/Publicar-Extracto.ps1) sube el CSV a `datos/AAAA-MM-DD.csv` en la rama predeterminada de un repositorio privado o interno. Usa un destino aprobado para los datos y autentica GitHub CLI con una cuenta que pueda escribir en esa rama. El script publica solo el archivo CSV indicado, con las columnas que seleccionaste al generarlo. [API de contenidos de GitHub](https://docs.github.com/es/rest/repos/contents)

Cuando la automatización de Copilot esté creada en ese repositorio, pasa su identificador a `-IdAutomatizacion`. El script solicita el análisis después de que GitHub confirma el commit y devuelve el identificador de la tarea. Usa una cuenta habilitada para ejecutar la automatización. [Automatizaciones de Copilot](https://docs.github.com/en/copilot/concepts/agent-capabilities/agent-powered-workflows-and-operations/about-automations) · [API de ejecución](https://docs.github.com/en/rest/agent-automations/agent-automations#run-an-automation)

En **Agents → Automations**, configura un disparador manual para que el script lo invoque por API. En la instrucción de Copilot, indica qué métricas revisar y cómo reportarlas. Puedes empezar con «Analiza el CSV indicado en el contexto. Compara con el extracto anterior disponible, indica ambos archivos y muestra los cálculos que respaldan el resumen. Si falta el extracto anterior, reporta solamente lo que puede verificarse con el archivo actual».

Agrega `-Repositorio` a la misma tarea para publicar el archivo generado en esa ejecución. Agrega `-IdAutomatizacion` cuando Copilot esté configurado en el repositorio.

```powershell
powershell.exe -NoProfile -File "C:\AlertaDiaria\excel\Actualizar-Extracto.ps1" -Libro "C:\Datos\AlertaDiaria.xlsx" -Tabla "Tabla1" -CarpetaSalida "C:\Datos\Extractos" -Repositorio "equipo/repositorio-privado" -IdAutomatizacion "ID_DE_LA_AUTOMATIZACION"
```
