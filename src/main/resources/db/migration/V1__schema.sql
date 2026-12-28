CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE usuario (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    login VARCHAR(60) NOT NULL UNIQUE,
    senha_hash VARCHAR(100) NOT NULL,
    perfil VARCHAR(20) NOT NULL CHECK (perfil IN ('ADMIN', 'ATENDENTE', 'LEITURISTA')),
    ativo BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE cliente (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome VARCHAR(150) NOT NULL,
    documento VARCHAR(14) NOT NULL UNIQUE,
    email VARCHAR(150),
    ativo BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE ligacao (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cliente_id BIGINT NOT NULL REFERENCES cliente (id),
    matricula VARCHAR(20) NOT NULL UNIQUE,
    endereco VARCHAR(250) NOT NULL,
    bairro VARCHAR(80) NOT NULL,
    categoria VARCHAR(20) NOT NULL CHECK (categoria IN ('RESIDENCIAL', 'COMERCIAL', 'INDUSTRIAL', 'PUBLICA')),
    servico VARCHAR(10) NOT NULL DEFAULT 'AGUA' CHECK (servico IN ('AGUA', 'ENERGIA')),
    tem_esgoto BOOLEAN NOT NULL DEFAULT TRUE,
    ativa BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE INDEX ix_ligacao_cliente ON ligacao (cliente_id);

CREATE TABLE hidrometro (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ligacao_id BIGINT NOT NULL REFERENCES ligacao (id),
    numero_serie VARCHAR(30) NOT NULL,
    digitos SMALLINT NOT NULL CHECK (digitos BETWEEN 4 AND 8),
    data_instalacao DATE NOT NULL,
    data_retirada DATE,
    CHECK (data_retirada IS NULL OR data_retirada >= data_instalacao),
    EXCLUDE USING gist (
        ligacao_id WITH =,
        daterange(data_instalacao, COALESCE(data_retirada, '9999-12-31'::date), '[)') WITH &&
    ),
    EXCLUDE USING gist (
        numero_serie WITH =,
        daterange(data_instalacao, COALESCE(data_retirada, '9999-12-31'::date), '[)') WITH &&
    )
);

CREATE TABLE leitura (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    hidrometro_id BIGINT NOT NULL REFERENCES hidrometro (id),
    usuario_id BIGINT NOT NULL REFERENCES usuario (id),
    referencia DATE NOT NULL CHECK (EXTRACT(DAY FROM referencia) = 1),
    data_leitura DATE NOT NULL,
    valor INTEGER NOT NULL CHECK (valor >= 0),
    origem VARCHAR(12) NOT NULL CHECK (origem IN ('INSTALACAO', 'CAMPO', 'ESTIMADA', 'RETIRADA')),
    status VARCHAR(10) NOT NULL CHECK (status IN ('VALIDA', 'PENDENTE', 'CANCELADA')),
    virada BOOLEAN NOT NULL DEFAULT FALSE,
    justificativa VARCHAR(300),
    substitui_id BIGINT REFERENCES leitura (id),
    idempotency_key UUID NOT NULL UNIQUE,
    payload_hash CHAR(64) NOT NULL,
    criado_em TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX ux_leitura_dia
    ON leitura (hidrometro_id, data_leitura)
    WHERE status <> 'CANCELADA';

CREATE INDEX ix_leitura_ref ON leitura (referencia, status);

CREATE TABLE tarifa (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    categoria VARCHAR(20) NOT NULL CHECK (categoria IN ('RESIDENCIAL', 'COMERCIAL', 'INDUSTRIAL', 'PUBLICA')),
    servico VARCHAR(10) NOT NULL CHECK (servico IN ('AGUA', 'ENERGIA')),
    vigencia_inicio DATE NOT NULL,
    vigencia_fim DATE,
    CHECK (vigencia_fim IS NULL OR vigencia_fim >= vigencia_inicio),
    consumo_minimo INTEGER NOT NULL CHECK (consumo_minimo >= 0),
    percentual_esgoto NUMERIC(5,4) NOT NULL CHECK (percentual_esgoto >= 0),
    aliquota_tributos NUMERIC(5,4) NOT NULL CHECK (aliquota_tributos >= 0),
    EXCLUDE USING gist (
        categoria WITH =,
        servico WITH =,
        daterange(vigencia_inicio, COALESCE(vigencia_fim, '9999-12-31'::date), '[]') WITH &&
    )
);

CREATE TABLE tarifa_faixa (
    tarifa_id BIGINT NOT NULL REFERENCES tarifa (id),
    limite_inferior INTEGER NOT NULL CHECK (limite_inferior >= 0),
    limite_superior INTEGER CHECK (limite_superior IS NULL OR limite_superior > limite_inferior),
    valor_unitario NUMERIC(10,4) NOT NULL CHECK (valor_unitario >= 0),
    PRIMARY KEY (tarifa_id, limite_inferior)
);

CREATE TABLE fatura (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ligacao_id BIGINT NOT NULL REFERENCES ligacao (id),
    tarifa_id BIGINT NOT NULL REFERENCES tarifa (id),
    referencia DATE NOT NULL CHECK (EXTRACT(DAY FROM referencia) = 1),
    consumo INTEGER NOT NULL,
    volume_faturado INTEGER NOT NULL CHECK (volume_faturado >= 0),
    credito_volume INTEGER NOT NULL DEFAULT 0 CHECK (credito_volume >= 0),
    valor_agua NUMERIC(12,2) NOT NULL,
    valor_esgoto NUMERIC(12,2) NOT NULL,
    valor_tributos NUMERIC(12,2) NOT NULL,
    valor_total NUMERIC(12,2) NOT NULL CHECK (valor_total >= 0),
    memoria_calculo JSONB NOT NULL,
    vencimento DATE NOT NULL,
    status VARCHAR(10) NOT NULL CHECK (status IN ('ABERTA', 'RETIDA', 'PAGA', 'CANCELADA'))
);

CREATE UNIQUE INDEX ux_fatura_ref
    ON fatura (ligacao_id, referencia)
    WHERE status <> 'CANCELADA';

CREATE TABLE alerta (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ligacao_id BIGINT NOT NULL REFERENCES ligacao (id),
    referencia DATE NOT NULL,
    tipo VARCHAR(20) NOT NULL,
    severidade VARCHAR(10) NOT NULL CHECK (severidade IN ('INFO', 'ATENCAO', 'CRITICO')),
    status VARCHAR(12) NOT NULL DEFAULT 'ABERTO'
        CHECK (status IN ('ABERTO', 'EM_ANALISE', 'CONFIRMADO', 'DESCARTADO', 'RESOLVIDO')),
    consumo INTEGER,
    media_referencia NUMERIC(10,2),
    observacao VARCHAR(500),
    criado_em TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (ligacao_id, referencia, tipo)
);

CREATE INDEX ix_alerta_abertos
    ON alerta (severidade, criado_em)
    WHERE status IN ('ABERTO', 'EM_ANALISE');

CREATE TABLE auditoria (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    usuario_id BIGINT NOT NULL REFERENCES usuario (id),
    acao VARCHAR(30) NOT NULL,
    entidade VARCHAR(30) NOT NULL,
    entidade_id BIGINT NOT NULL,
    antes JSONB,
    depois JSONB,
    criado_em TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX ix_auditoria_entidade ON auditoria (entidade, entidade_id);