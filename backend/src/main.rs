use std::{env, error::Error, net::SocketAddr, time::Duration};

use axum::{
    Router,
    extract::State,
    http::{StatusCode, header},
    response::IntoResponse,
    routing::get,
};
use sqlx::{PgPool, postgres::PgPoolOptions};
use tokio::{net::TcpListener, time::timeout};

const READINESS_TIMEOUT: Duration = Duration::from_secs(2);

async fn readiness(State(pool): State<PgPool>) -> impl IntoResponse {
    // Bound both pool acquisition and the query on an already-open connection.
    let probe = sqlx::query("SELECT 1").execute(&pool);
    let status = match timeout(READINESS_TIMEOUT, probe).await {
        Ok(Ok(_)) => StatusCode::OK,
        _ => StatusCode::SERVICE_UNAVAILABLE,
    };
    (status, [(header::CACHE_CONTROL, "no-store")])
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn Error>> {
    let database_url = env::var("DATABASE_URL").map_err(|_| "DATABASE_URL must be set")?;
    let bind_addr: SocketAddr = env::var("BIND_ADDR")
        .unwrap_or_else(|_| "127.0.0.1:8000".into())
        .parse()
        .map_err(|_| "BIND_ADDR must be an IP address and port")?;

    // The HTTP server can report 503 while PostgreSQL starts or restarts.
    let pool = PgPoolOptions::new()
        .connect_lazy(&database_url)
        .map_err(|_| "DATABASE_URL must be a valid PostgreSQL connection URL")?;
    let app = Router::new()
        .route("/api/ready", get(readiness))
        .with_state(pool);
    let listener = TcpListener::bind(bind_addr).await?;
    println!("Listening on http://{}", listener.local_addr()?);
    axum::serve(listener, app).await?;
    Ok(())
}
