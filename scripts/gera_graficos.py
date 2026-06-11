"""
gera_graficos.py — Gera os 5 gráficos de imagens/ consultando o Postgres.

As queries espelham as agregações dos arquivos sql/05–08 (mesmos filtros
F1–F6 definidos em sql/04_eda.sql), garantindo que cada gráfico seja
reprodutível e rastreável à análise de origem.

Uso (com o banco de pé — docker compose up -d):
    pip install psycopg2-binary matplotlib
    python scripts/gera_graficos.py
"""

import os
import psycopg2
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter

# ---------------------------------------------------------------- conexão ---

def carrega_env(caminho=".env"):
    env = {}
    if os.path.exists(caminho):
        for linha in open(caminho, encoding="utf-8"):
            linha = linha.strip()
            if linha and not linha.startswith("#") and "=" in linha:
                k, v = linha.split("=", 1)
                env[k.strip()] = v.strip()
    return env

ENV = carrega_env()
CONN = psycopg2.connect(
    host=os.getenv("PGHOST", "localhost"),
    port=int(ENV.get("POSTGRES_PORT", 5432)),
    dbname="airbnb_chicago",
    user=ENV.get("POSTGRES_USER", "airbnb"),
    password=ENV.get("POSTGRES_PASSWORD", ""),
)

def consulta(sql):
    with CONN.cursor() as cur:
        cur.execute(sql)
        return cur.fetchall()

# ------------------------------------------------------------------ estilo --

AZUL, LARANJA, CINZA, VERMELHO = "#1f4e79", "#e8772e", "#9aa5b1", "#c0392b"
plt.rcParams.update({
    "font.family": "DejaVu Sans", "axes.edgecolor": "#cccccc",
    "axes.labelcolor": "#333333", "text.color": "#333333",
    "xtick.color": "#555555", "ytick.color": "#555555",
})

def titulo(ax, t, sub):
    ax.set_title(t, fontsize=13, weight="bold", loc="left", pad=30)
    ax.text(0, 1.045, sub, transform=ax.transAxes, fontsize=9, color="#666666")

def estilo(ax, eixo="x"):
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    ax.grid(axis=eixo, color="#e8e8e8", lw=.8)
    ax.set_axisbelow(True)

def fonte(fig, sql):
    fig.text(.01, .012,
             f"Fonte: Inside Airbnb, Chicago (snapshot 22/09/2025) · query: {sql}",
             fontsize=7.5, color="#888888")

# ------------------------------------------------- agregado por bairro (05) --

POR_BAIRRO = """
WITH ocupacao_listing AS (
    SELECT listing_id,
           count(*) FILTER (WHERE NOT available)          AS dias_indisponiveis,
           count(*) FILTER (WHERE NOT available) / 365.0  AS taxa_ocupacao
    FROM core.calendar
    GROUP BY listing_id
)
SELECT l.neighbourhood_cleansed,
       count(l.price)                                                    AS n,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY l.price)::NUMERIC(10,2) AS preco,
       100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY o.taxa_ocupacao)::NUMERIC AS occ,
       percentile_cont(0.5) WITHIN GROUP
           (ORDER BY l.price * o.dias_indisponiveis)
           FILTER (WHERE l.price IS NOT NULL)::NUMERIC(12,2)             AS receita
FROM core.listings l
JOIN ocupacao_listing o ON o.listing_id = l.id
WHERE l.room_type <> 'Hotel room'
GROUP BY l.neighbourhood_cleansed
HAVING count(l.price) >= 30
"""

bairros = consulta(POR_BAIRRO)  # [(nome, n, preco, occ, receita)]

# ===== G1: receita por bairro ===============================================
top = sorted(bairros, key=lambda r: -r[4])[:10][::-1]
fig, ax = plt.subplots(figsize=(9, 5.4))
names = [r[0] for r in top]
vals = [float(r[4]) for r in top]
occs = [float(r[3]) for r in top]
bars = ax.barh(names, vals,
               color=[LARANJA if n == "Hyde Park" else AZUL for n in names], height=.62)
for b, v, o in zip(bars, vals, occs):
    ax.text(v + 250, b.get_y() + b.get_height() / 2,
            f"${v:,.0f} · occ {o:.0f}%", va="center", fontsize=8.5)
ax.set_xlim(0, max(vals) * 1.24)
titulo(ax, "Receita anual projetada por bairro (mediana por anúncio)",
       f"Top 10 entre {len(bairros)} bairros com ≥30 anúncios precificados · "
       "Hyde Park chega ao top-4 pela ocupação (53%), não pelo preço")
ax.xaxis.set_major_formatter(FuncFormatter(lambda x, _: f"${x:,.0f}"))
estilo(ax)
fonte(fig, "sql/05_ocupacao_receita.sql")
fig.tight_layout(rect=[0, .035, 1, 1])
fig.savefig("imagens/01_receita_por_bairro.png", dpi=150)
plt.close(fig)

# ===== G2: sazonalidade ======================================================
SAZONAL = """
SELECT to_char(date_trunc('month', date), 'YYYY-MM')                    AS mes,
       round(100.0 * count(*) FILTER (WHERE NOT available) / count(*), 1) AS pct,
       count(DISTINCT date) < extract(day FROM
           (date_trunc('month', min(date)) + INTERVAL '1 month - 1 day')::date)::INT
                                                                          AS parcial
FROM core.calendar
GROUP BY date_trunc('month', date)
ORDER BY date_trunc('month', date)
"""
linhas = consulta(SAZONAL)
labels = [f"{m[5:]}/{m[2:4]}" for m, _, _ in linhas]
pct = [float(p) for _, p, _ in linhas]
parcial = [bool(x) for _, _, x in linhas]

fig, ax = plt.subplots(figsize=(9, 5.2))
ax.plot(range(len(pct)), pct, color=AZUL, lw=2.2, marker="o", ms=5, zorder=3)
for i, (p, par) in enumerate(zip(pct, parcial)):
    if par:
        ax.plot(i, p, "o", ms=9, mfc="white", mec=VERMELHO, mew=1.6, zorder=4)
ax.axvspan(9.5, 11.5, color=LARANJA, alpha=.12)
ax.text(10.5, 54, "alta temporada\n(verão)", ha="center", fontsize=9,
        color=LARANJA, weight="bold")
ax.axvspan(3.5, 5.5, color=AZUL, alpha=.07)
ax.text(4.5, 54, "vale\n(inverno)", ha="center", fontsize=9, color=AZUL, weight="bold")
ax.set_xticks(range(len(pct)))
ax.set_xticklabels(labels, fontsize=8.5)
ax.set_ylabel("% de dias indisponíveis")
ax.set_ylim(0, 70)
titulo(ax, "Sazonalidade da demanda projetada — 12 meses à frente",
       "Círculos vermelhos = meses parciais; 10/25 inflado por proximidade do snapshot "
       "(viés de horizonte de reserva)")
estilo(ax, "y")
fonte(fig, "sql/06_sazonalidade.sql")
fig.tight_layout(rect=[0, .035, 1, 1])
fig.savefig("imagens/02_sazonalidade.png", dpi=150)
plt.close(fig)

# ===== G3: preço x ocupação ==================================================
fig, ax = plt.subplots(figsize=(9, 5.8))
xs = [float(r[2]) for r in bairros]
ys = [float(r[3]) for r in bairros]
ns = [r[1] for r in bairros]
ax.scatter(xs, ys, s=[20 + n / 4 for n in ns], color=AZUL, alpha=.45,
           edgecolor="white", lw=.5)
dest = {"Near North Side": (8, -14), "Hyde Park": (8, 6), "Loop": (8, 4),
        "Lake View": (8, 4), "Englewood": (8, 4), "South Chicago": (8, 4)}
idx = {r[0]: r for r in bairros}
for k, (dx, dy) in dest.items():
    if k not in idx:
        continue
    r = idx[k]
    ax.scatter(float(r[2]), float(r[3]), s=20 + r[1] / 4, color=LARANJA,
               edgecolor="white", lw=.6, zorder=3)
    ax.annotate(k, (float(r[2]), float(r[3])), textcoords="offset points",
                xytext=(dx, dy), fontsize=8.5, weight="bold")
ax.set_xlabel("Preço mediano por noite (US$)")
ax.set_ylabel("Ocupação estimada mediana (%)")
titulo(ax, "Preço não é receita: diária × ocupação por bairro",
       f"{len(bairros)} bairros com ≥30 anúncios precificados; tamanho do ponto = "
       "nº de anúncios · receita = preço × ocupação")
for s in ("top", "right"):
    ax.spines[s].set_visible(False)
ax.grid(color="#e8e8e8", lw=.8)
ax.set_axisbelow(True)
fonte(fig, "sql/05_ocupacao_receita.sql")
fig.tight_layout(rect=[0, .035, 1, 1])
fig.savefig("imagens/03_preco_vs_ocupacao.png", dpi=150)
plt.close(fig)

# ===== G4: licenças ==========================================================
LICENCAS = """
SELECT neighbourhood_cleansed,
       round(100.0 * count(*) FILTER (WHERE license IS NULL) / count(*), 1)
           AS pct_anuncios,
       round(100.0 * sum(number_of_reviews_ltm) FILTER (WHERE license IS NULL)
             / nullif(sum(number_of_reviews_ltm), 0), 1)                  AS pct_atividade
FROM core.listings
GROUP BY neighbourhood_cleansed
HAVING count(*) >= 30
ORDER BY 2 DESC
LIMIT 8
"""
lic = consulta(LICENCAS)[::-1]
fig, ax = plt.subplots(figsize=(9, 5.6))
names = [r[0] for r in lic]
pct_an = [float(r[1]) for r in lic]
pct_at = [float(r[2] or 0) for r in lic]
y = range(len(names))
ax.barh([i + .19 for i in y], pct_an, height=.36, color=CINZA,
        label="% dos anúncios sem licença")
ax.barh([i - .19 for i in y], pct_at, height=.36, color=VERMELHO,
        label="% da atividade real sem licença (reviews 12m)")
ax.set_yticks(list(y))
ax.set_yticklabels(names, fontsize=9)
for i, (a, b) in enumerate(zip(pct_an, pct_at)):
    ax.text(a + .8, i + .19, f"{a:.0f}%", va="center", fontsize=8, color="#666666")
    ax.text(b + .8, i - .19, f"{b:.1f}%", va="center", fontsize=8, color=VERMELHO)
ax.set_xlim(0, 80)
titulo(ax, "A métrica óbvia engana: anúncios sem licença × atividade real",
       "8 bairros (≥30 anúncios) com maior % sem licença · na cidade: 33% dos "
       "anúncios, mas só 3,2% da atividade")
ax.legend(loc="lower right", fontsize=8.5, frameon=False)
estilo(ax)
fonte(fig, "sql/07_licencas.sql")
fig.tight_layout(rect=[0, .035, 1, 1])
fig.savefig("imagens/04_licencas.png", dpi=150)
plt.close(fig)

# ===== G5: superhosts ========================================================
SUPERHOSTS = """
WITH ocupacao_listing AS (
    SELECT listing_id,
           count(*) FILTER (WHERE NOT available)          AS dias_indisponiveis,
           count(*) FILTER (WHERE NOT available) / 365.0  AS taxa_ocupacao
    FROM core.calendar
    GROUP BY listing_id
)
SELECT l.host_is_superhost,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY l.price)
           FILTER (WHERE l.price IS NOT NULL)::NUMERIC(10,2)             AS preco,
       100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY o.taxa_ocupacao)::NUMERIC AS occ,
       percentile_cont(0.5) WITHIN GROUP
           (ORDER BY l.price * o.dias_indisponiveis)
           FILTER (WHERE l.price IS NOT NULL)::NUMERIC(12,2)             AS receita,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY l.review_scores_rating)
           FILTER (WHERE l.review_scores_rating IS NOT NULL)::NUMERIC(3,2) AS score
FROM core.listings l
JOIN ocupacao_listing o ON o.listing_id = l.id
WHERE l.room_type <> 'Hotel room' AND l.host_is_superhost IS NOT NULL
GROUP BY l.host_is_superhost
"""
sh = {r[0]: r for r in consulta(SUPERHOSTS)}
fig, axes = plt.subplots(1, 4, figsize=(10, 4.4))
paineis = [(1, "Preço/noite", "${:,.0f}"), (2, "Ocupação estimada", "{:.1f}%"),
           (3, "Receita projetada", "${:,.0f}"), (4, "Score geral", "{:.2f}")]
for ax, (i, t, f) in zip(axes, paineis):
    vs = [float(sh[True][i]), float(sh[False][i])]
    bars = ax.bar(["Superhost", "Demais"], vs, color=[LARANJA, CINZA], width=.6)
    for b, v in zip(bars, vs):
        ax.text(b.get_x() + b.get_width() / 2, v * 1.01, f.format(v),
                ha="center", fontsize=9, weight="bold")
    ax.set_title(t, fontsize=10.5)
    ax.set_ylim((4.0, 5.05) if i == 4 else (0, max(vs) * 1.18))
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    ax.grid(axis="y", color="#e8e8e8", lw=.8)
    ax.set_axisbelow(True)
    ax.tick_params(labelsize=9)
fig.suptitle("O prêmio do superhost é composto: preço E ocupação (medianas)",
             fontsize=13, weight="bold", x=.012, ha="left")
fonte(fig, "sql/08_superhosts.sql")
fig.tight_layout(rect=[0, .05, 1, .92])
fig.savefig("imagens/05_superhosts.png", dpi=150)
plt.close(fig)

CONN.close()
print("5 gráficos gerados em imagens/")
