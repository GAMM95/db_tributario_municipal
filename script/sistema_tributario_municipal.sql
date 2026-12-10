/*==============================================================================
  SISTEMA TRIBUTARIO MUNICIPAL - PERÚ
  Motor      : SQL Server 2019+ (probado en sintaxis 2019/2022)
  Ejecución  : sobre una instancia limpia. Ejecutar completo y en orden.

  MÓDULOS (un esquema por módulo)
    cat  Catálogos generales: documentos, estado civil, tipos de vía y de unidad urbana, UIT, IPM, TIM, feriados
    ubi  Ubicaciones: ubigeo, sectores, barrios, vías, direcciones (tramos de lotes) y zonificación de arbitrios
    per  Personas, contribuyentes, representantes, beneficios tributarios
    seg  Seguridad: usuarios, roles, permisos, auditoría
    tri  Tributos, calendario, parámetros anuales, escala predial, amnistías
    arb  Arbitrios: ordenanzas, costos, tasas por zona/cuadrante/área verde, determinación
    pre  Predios: catastro, propiedad, DJ, autovalúo, determinación predial, alcabala
    veh  Impuesto al patrimonio vehicular
    ope  Licencias, TUPA (derechos), infracciones y multas
    cc   Cuenta corriente: deuda, valores (OP/RD/RM), notificaciones,
         movimientos, condonación, prescripción
    rec  Reclamos / recursos y devoluciones
    fra  Fraccionamiento (convenios, cuotas, garantías)
    coa  Cobranza coactiva (Ley 26979)
    caj  Caja: aperturas, pagos, medios de pago, arqueos, depósitos

  BASE NORMATIVA DE REFERENCIA (verificar versión vigente con asesoría legal)
    - TUO del Código Tributario (D.S. 133-2013-EF): Art. 31 imputación de pagos,
      Art. 33 interés moratorio (TIM), Art. 36 fraccionamiento, Art. 43 prescripción,
      Art. 78 orden de pago, Art. 104 notificaciones, Arts. 132+ reclamación.
    - TUO de la Ley de Tributación Municipal (D.S. 156-2004-EF): Impuesto Predial
      (Arts. 8-23), Alcabala (21-29), Patrimonio Vehicular (30-37), tasas y arbitrios
      (Arts. 68-69), publicación/ratificación de ordenanzas de arbitrios (Art. 69-A).
    - Ley 26979 (Procedimiento de Ejecución Coactiva) y su TUO (D.S. 018-2008-JUS).
    - Ley 30490 (Persona Adulta Mayor) para deducción de la base imponible predial.
==============================================================================*/
USE master;
GO
IF DB_ID(N'BD_TRIBUTARIA_MUNICIPAL') IS NULL
    CREATE DATABASE BD_TRIBUTARIA_MUNICIPAL COLLATE Modern_Spanish_CI_AS;
GO
USE BD_TRIBUTARIA_MUNICIPAL;
GO
SET NOCOUNT ON;
GO

--  1. ESQUEMAS
CREATE SCHEMA cat;  GO
CREATE SCHEMA ubi;  GO
CREATE SCHEMA per;  GO
CREATE SCHEMA seg;  GO
CREATE SCHEMA tri;  GO
CREATE SCHEMA arb;  GO
CREATE SCHEMA pre;  GO
CREATE SCHEMA veh;  GO
CREATE SCHEMA ope;  GO
CREATE SCHEMA cc;   GO
CREATE SCHEMA rec;  GO
CREATE SCHEMA fra;  GO
CREATE SCHEMA coa;  GO
CREATE SCHEMA caj;  GO

-- 2. CAT - CATÁLOGOS GENERALES
CREATE TABLE cat.municipalidad (
    id_municipalidad TINYINT NOT NULL CONSTRAINT PK_municipalidad PRIMARY KEY
                     CONSTRAINT CK_municipalidad_unica CHECK (id_municipalidad = 1),
    ruc              CHAR(11)      NOT NULL,
    razon_social     NVARCHAR(200) NOT NULL,
    ubigeo           CHAR(6)       NOT NULL,           -- FK a ubi.distrito (se agrega al final de la sección UBI)
    direccion        NVARCHAR(200) NULL,
    telefono         VARCHAR(20)   NULL,
    correo           NVARCHAR(120) NULL,
    sitio_web        NVARCHAR(150) NULL
);
GO

CREATE TABLE cat.tipo_documento_identidad (          -- Catálogo SUNAT N.º 06
    id_tipo_documento TINYINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_tipo_doc PRIMARY KEY,
    codigo            CHAR(1)      NOT NULL CONSTRAINT UQ_tipo_doc_codigo UNIQUE,
    nombre            NVARCHAR(60) NOT NULL,
    longitud_min      TINYINT      NOT NULL,
    longitud_max      TINYINT      NOT NULL,
    solo_numerico     BIT          NOT NULL DEFAULT 0
);
GO

CREATE TABLE cat.estado_civil (
    id_estado_civil TINYINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_estado_civil PRIMARY KEY,
    nombre          NVARCHAR(30) NOT NULL CONSTRAINT UQ_estado_civil UNIQUE
);
GO

CREATE TABLE cat.tipo_via (
    id_tipo_via TINYINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_tipo_via PRIMARY KEY,
    abreviatura VARCHAR(5)    NOT NULL CONSTRAINT UQ_tipo_via_abrev UNIQUE,
    nombre      NVARCHAR(40)  NOT NULL
);
GO

CREATE TABLE cat.tipo_unidad_urbana (                -- tipo de unidad urbana que corresponde al sector
    id_tipo_unidad_urbana TINYINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_tipo_unidad_urbana PRIMARY KEY,
    abreviatura           VARCHAR(8)   NOT NULL CONSTRAINT UQ_tipo_unidad_urbana_abrev UNIQUE,
    nombre                NVARCHAR(50) NOT NULL
);
GO

CREATE TABLE cat.uit (
    anio            SMALLINT      NOT NULL CONSTRAINT PK_uit PRIMARY KEY,
    valor           DECIMAL(12,2) NOT NULL CHECK (valor > 0),
    decreto_supremo VARCHAR(40)   NULL
);
GO

CREATE TABLE cat.ipm (                               -- Índice de Precios al Por Mayor (INEI)
    anio   SMALLINT      NOT NULL,
    mes    TINYINT       NOT NULL CHECK (mes BETWEEN 1 AND 12),
    indice DECIMAL(14,6) NOT NULL CHECK (indice > 0),
    CONSTRAINT PK_ipm PRIMARY KEY (anio, mes)
);
GO

CREATE TABLE cat.tim_vigencia (                      -- Tasa de Interés Moratorio mensual (%) - Art. 33 CT
    id_tim      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_tim PRIMARY KEY,
    fecha_desde DATE          NOT NULL,
    fecha_hasta DATE          NULL,
    tim_mensual DECIMAL(7,4)  NOT NULL CHECK (tim_mensual >= 0),
    base_legal  NVARCHAR(200) NULL,
    CONSTRAINT UQ_tim_desde UNIQUE (fecha_desde),
    CONSTRAINT CK_tim_fechas CHECK (fecha_hasta IS NULL OR fecha_hasta >= fecha_desde)
);
GO

CREATE TABLE cat.feriado (
    fecha       DATE         NOT NULL CONSTRAINT PK_feriado PRIMARY KEY,
    descripcion NVARCHAR(100) NOT NULL
);
GO


-- 3. UBI - UBICACIONES
CREATE TABLE ubi.departamento (
    id_departamento TINYINT      NOT NULL CONSTRAINT PK_departamento PRIMARY KEY,
    codigo          CHAR(2)      NOT NULL CONSTRAINT UQ_departamento_codigo UNIQUE,
    nombre          NVARCHAR(60) NOT NULL
);

CREATE TABLE ubi.provincia (
    id_provincia    SMALLINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_provincia PRIMARY KEY,
    id_departamento TINYINT      NOT NULL CONSTRAINT FK_provincia_dep REFERENCES ubi.departamento(id_departamento),
    codigo          CHAR(2)      NOT NULL,
    nombre          NVARCHAR(60) NOT NULL,
    CONSTRAINT UQ_provincia UNIQUE (id_departamento, codigo)
);

CREATE TABLE ubi.distrito (
    id_distrito  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_distrito PRIMARY KEY,
    id_provincia SMALLINT     NOT NULL CONSTRAINT FK_distrito_prov REFERENCES ubi.provincia(id_provincia),
    codigo       CHAR(2)      NOT NULL,
    ubigeo       CHAR(6)      NOT NULL CONSTRAINT UQ_distrito_ubigeo UNIQUE,
    nombre       NVARCHAR(80) NOT NULL,
    CONSTRAINT UQ_distrito UNIQUE (id_provincia, codigo)
);

ALTER TABLE cat.municipalidad ADD CONSTRAINT FK_municipalidad_distrito
    FOREIGN KEY (ubigeo) REFERENCES ubi.distrito(ubigeo);

CREATE TABLE ubi.sector (                            -- nivel superior de la estructura urbana
    id_sector             SMALLINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_sector PRIMARY KEY,
    id_distrito           INT      NOT NULL CONSTRAINT FK_sector_distrito REFERENCES ubi.distrito(id_distrito),
    id_tipo_unidad_urbana TINYINT  NOT NULL CONSTRAINT FK_sector_tuu REFERENCES cat.tipo_unidad_urbana(id_tipo_unidad_urbana),
    nombre                NVARCHAR(80) NOT NULL,
    activo                BIT          NOT NULL DEFAULT 1,
    CONSTRAINT UQ_sector_nombre UNIQUE (id_distrito, nombre)
);

CREATE TABLE ubi.barrio (                            -- pertenece a un sector (no todos los sectores tienen barrios)
    id_barrio INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_barrio PRIMARY KEY,
    id_sector SMALLINT      NOT NULL CONSTRAINT FK_barrio_sector REFERENCES ubi.sector(id_sector),
    nombre    NVARCHAR(120) NOT NULL,
    activo    BIT           NOT NULL DEFAULT 1,
    CONSTRAINT UQ_barrio_nombre UNIQUE (id_sector, nombre),
    CONSTRAINT UQ_barrio_sector UNIQUE (id_barrio, id_sector)              -- soporte FK compuesta de ubi.direccion
);

CREATE TABLE ubi.via (                               -- la vía como entidad única; se ubica por sector_via o barrio_via
    id_via      INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_via PRIMARY KEY,
    id_tipo_via TINYINT       NOT NULL CONSTRAINT FK_via_tipo REFERENCES cat.tipo_via(id_tipo_via),
    nombre      NVARCHAR(120) NOT NULL,
    activo      BIT           NOT NULL DEFAULT 1,
    CONSTRAINT UQ_via UNIQUE (id_tipo_via, nombre)
);
CREATE TABLE ubi.sector_via (                        -- vías que pertenecen directamente a un sector (sector sin barrios)
    id_sector_via INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_sector_via PRIMARY KEY,
    id_sector     SMALLINT NOT NULL CONSTRAINT FK_sectorvia_sector REFERENCES ubi.sector(id_sector),
    id_via        INT      NOT NULL CONSTRAINT FK_sectorvia_via REFERENCES ubi.via(id_via),
    activo        BIT      NOT NULL DEFAULT 1,
    CONSTRAINT UQ_sector_via        UNIQUE (id_sector, id_via),
    CONSTRAINT UQ_sector_via_sector UNIQUE (id_sector_via, id_sector)      -- soporte FK compuesta de ubi.direccion
);

CREATE TABLE ubi.barrio_via (                        -- vías que pertenecen a un barrio
    id_barrio_via INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_barrio_via PRIMARY KEY,
    id_barrio     INT NOT NULL CONSTRAINT FK_barriovia_barrio REFERENCES ubi.barrio(id_barrio),
    id_via        INT NOT NULL CONSTRAINT FK_barriovia_via REFERENCES ubi.via(id_via),
    activo        BIT NOT NULL DEFAULT 1,
    CONSTRAINT UQ_barrio_via        UNIQUE (id_barrio, id_via),
    CONSTRAINT UQ_barrio_via_barrio UNIQUE (id_barrio_via, id_barrio)      -- soporte FK compuesta de ubi.direccion
);

-- Zonificación de arbitrios definida por Ordenanza Municipal. El cobro depende SOLO de la dirección.
CREATE TABLE ubi.zona_limpieza (                     -- Limpieza pública: zonas
    id_zona_limpieza SMALLINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_zona_limpieza PRIMARY KEY,
    codigo           VARCHAR(10)   NOT NULL CONSTRAINT UQ_zona_limpieza_cod UNIQUE,
    nombre           NVARCHAR(100) NOT NULL,
    activo           BIT NOT NULL DEFAULT 1
);

CREATE TABLE ubi.ruta_parques (                      -- Parques y jardines: rutas de mantenimiento
    id_ruta INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ruta_parques PRIMARY KEY,
    codigo  VARCHAR(10)   NOT NULL CONSTRAINT UQ_ruta_parques_cod UNIQUE,
    nombre  NVARCHAR(100) NOT NULL,
    activo  BIT NOT NULL DEFAULT 1
);
CREATE TABLE ubi.ubicacion_area_verde (              -- parque/jardín dentro de una ruta
    id_ubicacion_area_verde INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ubicacion_area_verde PRIMARY KEY,
    id_ruta                 INT NOT NULL CONSTRAINT FK_areaverde_ruta REFERENCES ubi.ruta_parques(id_ruta),
    codigo                  VARCHAR(10)   NOT NULL,
    nombre                  NVARCHAR(120) NOT NULL,
    activo                  BIT NOT NULL DEFAULT 1,
    CONSTRAINT UQ_areaverde_codigo UNIQUE (id_ruta, codigo),
    CONSTRAINT UQ_areaverde_ruta   UNIQUE (id_ubicacion_area_verde, id_ruta)   -- soporte FK compuesta de ubi.direccion
);
CREATE TABLE ubi.cuadrante_serenazgo (               -- Serenazgo: cuadrantes (catálogo); su composición depende de cada OM
    id_cuadrante INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_cuadrante PRIMARY KEY,
    codigo       VARCHAR(10)   NOT NULL CONSTRAINT UQ_cuadrante_codigo UNIQUE,
    nombre       NVARCHAR(100) NOT NULL,
    activo       BIT NOT NULL DEFAULT 1
);

CREATE TABLE ubi.cuadrante_composicion (             -- por OM: un cuadrante = sectores completos y/o barrios específicos
    id_cuadrante_comp INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_cuadrante_comp PRIMARY KEY,
    id_cuadrante      INT NOT NULL CONSTRAINT FK_cuadcomp_cuadrante REFERENCES ubi.cuadrante_serenazgo(id_cuadrante),
    id_ordenanza      INT NOT NULL,                  -- FK a arb.ordenanza (se agrega en la sección ARB)
    id_sector         SMALLINT NULL CONSTRAINT FK_cuadcomp_sector REFERENCES ubi.sector(id_sector),
    id_barrio         INT      NULL CONSTRAINT FK_cuadcomp_barrio REFERENCES ubi.barrio(id_barrio),
    CONSTRAINT CK_cuadcomp_uno CHECK ((id_sector IS NOT NULL AND id_barrio IS NULL)
                                   OR (id_sector IS NULL AND id_barrio IS NOT NULL))
);

CREATE UNIQUE INDEX UX_cuadcomp_sector ON ubi.cuadrante_composicion(id_ordenanza, id_sector) WHERE id_sector IS NOT NULL;
CREATE UNIQUE INDEX UX_cuadcomp_barrio ON ubi.cuadrante_composicion(id_ordenanza, id_barrio) WHERE id_barrio IS NOT NULL;

-- DIRECCIÓN = TRAMO: conjunto de lotes de un lado de una cuadra.
-- Las FK compuestas obligan a que sector, barrio y vía sean coherentes entre sí.
CREATE TABLE ubi.direccion (
    id_direccion            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_direccion PRIMARY KEY,
    id_sector               SMALLINT NOT NULL CONSTRAINT FK_direccion_sector REFERENCES ubi.sector(id_sector),
    id_sector_via           INT      NULL,           -- vía de un sector sin barrios
    id_barrio               INT      NULL,
    id_barrio_via           INT      NULL,           -- vía dentro del barrio
    cuadra                  TINYINT     NOT NULL,
    manzana                 VARCHAR(10) NOT NULL DEFAULT '',
    lado                    CHAR(1)     NOT NULL CHECK (lado IN ('P','I','A')),      -- Par, Impar, Ambos
    lote_inicial            INT         NOT NULL CHECK (lote_inicial >= 1),
    lote_final              INT         NOT NULL,
    id_zona_limpieza        SMALLINT    NULL CONSTRAINT FK_direccion_zona REFERENCES ubi.zona_limpieza(id_zona_limpieza),   -- NULL = sin servicio
    id_ruta                 INT         NULL,
    id_ubicacion_area_verde INT         NULL,
    referencia              NVARCHAR(200) NULL,
    activo                  BIT         NOT NULL DEFAULT 1,
    creado_por              INT         NULL,
    creado_en               DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    modificado_por          INT         NULL,
    modificado_en           DATETIME2(0) NULL,
    CONSTRAINT FK_direccion_sectorvia FOREIGN KEY (id_sector_via, id_sector)
        REFERENCES ubi.sector_via(id_sector_via, id_sector),
    CONSTRAINT FK_direccion_barrio    FOREIGN KEY (id_barrio, id_sector)
        REFERENCES ubi.barrio(id_barrio, id_sector),
    CONSTRAINT FK_direccion_barriovia FOREIGN KEY (id_barrio_via, id_barrio)
        REFERENCES ubi.barrio_via(id_barrio_via, id_barrio),
    CONSTRAINT FK_direccion_ruta      FOREIGN KEY (id_ruta) REFERENCES ubi.ruta_parques(id_ruta),
    CONSTRAINT FK_direccion_areaverde FOREIGN KEY (id_ubicacion_area_verde, id_ruta)
        REFERENCES ubi.ubicacion_area_verde(id_ubicacion_area_verde, id_ruta),
    CONSTRAINT CK_direccion_via    CHECK ((id_sector_via IS NOT NULL AND id_barrio_via IS NULL)
                                       OR (id_sector_via IS NULL AND id_barrio_via IS NOT NULL)),
    CONSTRAINT CK_direccion_barrio CHECK ((id_barrio IS NULL AND id_barrio_via IS NULL)
                                       OR (id_barrio IS NOT NULL AND id_barrio_via IS NOT NULL)),
    CONSTRAINT CK_direccion_lotes  CHECK (lote_final >= lote_inicial),
    CONSTRAINT CK_direccion_ruta   CHECK (id_ubicacion_area_verde IS NULL OR id_ruta IS NOT NULL)
);
CREATE INDEX IX_direccion_sectorvia ON ubi.direccion(id_sector_via, cuadra) WHERE id_sector_via IS NOT NULL;
CREATE INDEX IX_direccion_barriovia ON ubi.direccion(id_barrio_via, cuadra) WHERE id_barrio_via IS NOT NULL;
CREATE INDEX IX_direccion_sector    ON ubi.direccion(id_sector);
GO

CREATE TRIGGER ubi.trg_direccion_solape ON ubi.direccion AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1
        FROM inserted a
        JOIN ubi.direccion b
          ON b.id_direccion <> a.id_direccion
         AND ISNULL(b.id_sector_via, 0) = ISNULL(a.id_sector_via, 0)
         AND ISNULL(b.id_barrio_via, 0) = ISNULL(a.id_barrio_via, 0)
         AND b.cuadra = a.cuadra AND b.manzana = a.manzana
         AND (a.lado = 'A' OR b.lado = 'A' OR a.lado = b.lado)
         AND a.lote_inicial <= b.lote_final AND b.lote_inicial <= a.lote_final
        WHERE a.activo = 1 AND b.activo = 1)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 50002, N'El tramo se solapa con otro tramo activo (misma vía, cuadra, manzana, lado y rango de lotes).', 1;
    END
END;
GO