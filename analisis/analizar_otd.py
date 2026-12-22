"""Calcula el OTD de un extracto diario sin depender de paquetes externos."""

import argparse
import csv
import json
from collections import Counter, defaultdict
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from decimal import Decimal, InvalidOperation
from pathlib import Path


MOTIVOS_CUMPLE = {"cumple", "cumple adelantado"}
DIMENSIONES = ("flujo_ag", "region", "delivery_method")
CAMPOS_REQUERIDOS = {"rango_fecha_hasta", "motivo2_rec", "tasks"}


@dataclass
class Volumen:
    tareas: int = 0
    cumplidas: int = 0

    def agregar(self, tareas, cumplidas):
        self.tareas += tareas
        self.cumplidas += cumplidas

    @property
    def tasa(self):
        return self.cumplidas / self.tareas if self.tareas else None

    def resumen(self):
        return {
            "tareas": self.tareas,
            "cumplidas": self.cumplidas,
            "fuera_de_cumplimiento": self.tareas - self.cumplidas,
            "otd_pct": round(100 * self.tasa, 4) if self.tasa is not None else None,
        }


def leer_fecha(valor):
    try:
        return datetime.fromisoformat(valor).date()
    except ValueError:
        return datetime.strptime(valor, "%d-%m-%Y").date()


def leer_conteo(valor):
    numero = Decimal(valor)
    if not numero.is_finite() or numero < 0 or numero != numero.to_integral_value():
        raise ValueError("se esperaba un número entero no negativo")
    return int(numero)


def leer_extracto(ruta):
    por_fecha = defaultdict(Volumen)
    por_dimension = defaultdict(lambda: defaultdict(Volumen))
    motivos_fuera = defaultdict(Counter)
    filas = 0
    filas_sin_motivo = 0
    tareas_sin_motivo = 0
    discrepancias = 0

    with ruta.open(encoding="utf-8-sig", newline="") as archivo:
        primera_linea = archivo.readline()
        if not primera_linea.strip():
            raise ValueError(f"{ruta.name}: el CSV está vacío")
        dialecto = csv.Sniffer().sniff(primera_linea, delimiters=";,")
        archivo.seek(0)
        lector = csv.DictReader(archivo, dialect=dialecto)
        lector.fieldnames = [nombre.strip().casefold() for nombre in lector.fieldnames]
        if len(set(lector.fieldnames)) != len(lector.fieldnames):
            raise ValueError(f"{ruta.name}: hay encabezados duplicados")
        faltantes = CAMPOS_REQUERIDOS.difference(lector.fieldnames)
        if faltantes:
            raise ValueError(f"{ruta.name}: faltan columnas {', '.join(sorted(faltantes))}")
        dimensiones = [nombre for nombre in DIMENSIONES if nombre in lector.fieldnames]
        verifica_cumple = "tasks_cumple" in lector.fieldnames

        for fila in lector:
            if None in fila or any(valor is None for valor in fila.values()):
                raise ValueError(f"{ruta.name}: fila CSV incompleta o con columnas extra (línea {lector.line_num})")
            try:
                fecha = leer_fecha(fila["rango_fecha_hasta"].strip())
                tareas = leer_conteo(fila["tasks"].strip())
            except (ValueError, InvalidOperation) as error:
                raise ValueError(f"{ruta.name}: fecha o cantidad inválida en la línea {lector.line_num}") from error

            motivo = " ".join(fila["motivo2_rec"].split())
            cumplidas = tareas if motivo.casefold() in MOTIVOS_CUMPLE else 0
            filas += 1
            por_fecha[fecha].agregar(tareas, cumplidas)
            if not motivo:
                filas_sin_motivo += 1
                tareas_sin_motivo += tareas
            if tareas > cumplidas:
                motivos_fuera[fecha][motivo or "Sin motivo"] += tareas - cumplidas
            for dimension in dimensiones:
                etiqueta = fila[dimension].strip() or "Sin informar"
                por_dimension[fecha][dimension, etiqueta].agregar(tareas, cumplidas)

            if verifica_cumple:
                try:
                    discrepancias += leer_conteo(fila["tasks_cumple"].strip()) != cumplidas
                except (ValueError, InvalidOperation):
                    discrepancias += 1

    calidad = {
        "filas": filas,
        "filas_sin_motivo": filas_sin_motivo,
        "tareas_sin_motivo": tareas_sin_motivo,
        "filas_tasks_cumple_distintas_de_la_regla": discrepancias if verifica_cumple else None,
    }
    return por_fecha, por_dimension, motivos_fuera, calidad


def fecha_en_nombre(ruta):
    try:
        fecha = date.fromisoformat(ruta.stem)
    except ValueError:
        return None
    return fecha if ruta.stem == fecha.isoformat() else None


def buscar_comparacion(ruta, fecha_extracto, fecha_principal, por_fecha):
    fecha_anterior = fecha_principal - timedelta(days=1)
    principal = por_fecha[fecha_principal]
    comparacion = {"fecha_compromiso": fecha_anterior.isoformat(), "estado": "sin_datos_comparables"}
    if principal.tasa is None:
        return comparacion

    referencia = por_fecha.get(fecha_anterior)
    origen = ruta.name
    if referencia is None:
        # Usa como máximo el extracto inmediatamente anterior, con tiempo para observar ese compromiso.
        anteriores = [(fecha, candidato) for candidato in ruta.parent.glob("????-??-??.csv")
                      if (fecha := fecha_en_nombre(candidato)) and fecha_anterior < fecha < fecha_extracto]
        if anteriores:
            _, ruta_anterior = max(anteriores)
            try:
                fechas_anteriores, _, _, _ = leer_extracto(ruta_anterior)
            except (OSError, ValueError, csv.Error) as error:
                return {**comparacion, "estado": "extracto_anterior_invalido", "detalle": str(error)}
            referencia = fechas_anteriores.get(fecha_anterior)
            origen = ruta_anterior.name
    if referencia is not None and referencia.tasa is not None:
        comparacion.update({
            "estado": "disponible",
            "archivo": origen,
            **referencia.resumen(),
            "variacion_pp": round(100 * (principal.tasa - referencia.tasa), 4),
        })
    return comparacion


def analizar(ruta, fecha_extracto):
    por_fecha, por_dimension, motivos_fuera, calidad = leer_extracto(ruta)
    anteriores = [fecha for fecha in por_fecha if fecha < fecha_extracto]
    fecha_principal = max(anteriores, default=None)
    resultado = {
        "archivo": ruta.name,
        "fecha_extracto": fecha_extracto.isoformat(),
        "definicion_otd": "SUM(tasks con motivo2_rec Cumple o Cumple Adelantado) / SUM(tasks)",
        "calidad": calidad,
        "fechas_de_compromiso": [
            {"fecha": fecha.isoformat(), "anterior_al_extracto": fecha < fecha_extracto, **volumen.resumen()}
            for fecha, volumen in sorted(por_fecha.items())
        ],
        "fecha_principal": None,
        "resumen": None,
        "comparacion_dia_anterior": None,
        "dimensiones": {},
        "motivos_fuera_de_cumplimiento": [],
    }
    if fecha_principal is None:
        return resultado

    resultado["fecha_principal"] = fecha_principal.isoformat()
    resultado["resumen"] = por_fecha[fecha_principal].resumen()
    resultado["comparacion_dia_anterior"] = buscar_comparacion(ruta, fecha_extracto, fecha_principal, por_fecha)
    segmentos = sorted(por_dimension[fecha_principal].items(), key=lambda par: (
        par[0][0], -(par[1].tareas - par[1].cumplidas), -par[1].tareas, par[0][1].casefold(),
    ))
    for (dimension, segmento), volumen in segmentos:
        resultado["dimensiones"].setdefault(dimension, []).append({"segmento": segmento, **volumen.resumen()})
    resultado["motivos_fuera_de_cumplimiento"] = [
        {"motivo": motivo, "tareas": tareas}
        for motivo, tareas in sorted(motivos_fuera[fecha_principal].items(), key=lambda par: (-par[1], par[0]))
    ]
    return resultado


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", type=Path, help="CSV UTF-8 con separador coma o punto y coma")
    parser.add_argument("--fecha-extracto", type=date.fromisoformat,
                        help="Fecha AAAA-MM-DD para un CSV cuyo nombre no contiene la fecha de extracción")
    args = parser.parse_args()
    fecha_extracto = args.fecha_extracto or fecha_en_nombre(args.csv)
    if fecha_extracto is None:
        parser.error("indica --fecha-extracto o usa un archivo con nombre AAAA-MM-DD.csv")
    try:
        resultado = analizar(args.csv, fecha_extracto)
    except (OSError, ValueError, csv.Error) as error:
        parser.exit(1, f"{error}\n")
    print(json.dumps(resultado, indent=2, ensure_ascii=True))


if __name__ == "__main__":
    main()
