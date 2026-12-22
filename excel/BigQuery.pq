let
    NombreDSN = "BigQuery",
    ConsultaSQL = "SELECT 1 AS prueba",
    Resultado = Odbc.Query([dsn = NombreDSN], ConsultaSQL)
in
    Resultado
