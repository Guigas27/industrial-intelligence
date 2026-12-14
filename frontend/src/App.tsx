const metrics = [
  { label: "Equipamentos cadastrados", value: "—", note: "Aguardando integração" },
  { label: "Alertas em aberto", value: "—", note: "Sem dados operacionais" },
  { label: "Unidades industriais", value: "—", note: "Nenhuma unidade cadastrada" },
  { label: "Disponibilidade", value: "—", note: "Indicador ainda não calculado" },
];

export default function App() {
  return (
    <main className="app-shell">
      <aside className="sidebar">
        <div className="brand-mark">II</div>
        <div className="brand-name">Industrial<br />Intelligence</div>
        <p className="sidebar-caption">PLATAFORMA INDUSTRIAL</p>
        <nav>
          <a className="active" href="#overview">Visão geral</a>
          <a href="#equipment">Equipamentos</a>
          <a href="#maintenance">Manutenção</a>
          <a href="#data">Integração de dados</a>
          <a href="#alerts">Alertas</a>
          <a href="#reports">Relatórios</a>
        </nav>
        <div className="sidebar-footer">Ambiente de desenvolvimento</div>
      </aside>

      <section className="content" id="overview">
        <header className="topbar">
          <div>
            <span className="eyebrow">PAINEL OPERACIONAL</span>
            <h1>Visão geral</h1>
          </div>
          <span className="status-pill">Protótipo inicial</span>
        </header>

        <section className="welcome">
          <div>
            <p className="eyebrow light">INDUSTRIAL INTELLIGENCE</p>
            <h2>Dados organizados.<br />Decisões mais conscientes.</h2>
            <p>Base inicial da plataforma para gestão e análise de operações industriais.</p>
          </div>
          <div className="welcome-symbol" aria-hidden="true">II</div>
        </section>

        <div className="section-heading">
          <div>
            <h2>Indicadores principais</h2>
            <p>Os valores serão preenchidos após a integração com a API e o banco de dados.</p>
          </div>
        </div>

        <section className="metric-grid">
          {metrics.map((metric) => (
            <article className="metric-card" key={metric.label}>
              <p>{metric.label}</p>
              <strong>{metric.value}</strong>
              <span>{metric.note}</span>
            </article>
          ))}
        </section>

        <section className="lower-grid">
          <article className="panel">
            <div className="panel-heading">
              <h3>Atividade operacional</h3>
              <span className="muted-tag">Sem dados</span>
            </div>
            <div className="empty-state">
              <div className="empty-icon">↗</div>
              <strong>Aguardando conexão</strong>
              <p>Quando os dados forem integrados, esta área poderá apresentar tendências e indicadores.</p>
            </div>
          </article>
          <article className="panel">
            <div className="panel-heading">
              <h3>Alertas recentes</h3>
              <span className="muted-tag">0 registros</span>
            </div>
            <div className="empty-state compact">
              <div className="empty-icon">✓</div>
              <strong>Nenhum alerta disponível</strong>
              <p>Os alertas aparecerão aqui após a implementação do módulo de análise.</p>
            </div>
          </article>
        </section>
        <footer>Industrial Intelligence · Versão 0.1.0 · Interface demonstrativa</footer>
      </section>
    </main>
  );
}
