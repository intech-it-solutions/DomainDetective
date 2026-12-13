# DomainDetective self-host: Caddy front (static SPA under /tools/ + SPA fallback) + dotnet API.
FROM mcr.microsoft.com/dotnet/sdk:10.0
WORKDIR /src
COPY . .
RUN dotnet publish DomainDetective.OnlineHost/DomainDetective.OnlineHost.csproj  -c Release -o /app/host \
 && dotnet publish DomainDetective.Website/DomainDetective.Website.csproj        -c Release -o /app/webpub \
 && dotnet publish DomainDetective.CLI/DomainDetective.CLI.csproj                -c Release -f net10.0 -o /app/cli \
 && dotnet publish DomainDetective.PowerShell/DomainDetective.PowerShell.csproj  -c Release -f net10.0 -o /app/psmodule
# Serve the app under /tools/ (its NATIVE base href - do NOT rewrite it). Substitute cosmetic tokens.
RUN mkdir -p /app/site/tools && cp -r /app/webpub/wwwroot/. /app/site/tools/ \
 && sed -i 's/__DD_PAGE_TITLE__/Domain Detective/g; s/__DD_LOADING_TITLE__/Domain Detective/g; s/__DD_LOADING_TEXT__/Loading.../g; s#__DD_META_DESCRIPTION__#Domain and email security auditing#g; s/__DD_OG_TITLE__/Domain Detective/g; s#__DD_OG_DESCRIPTION__#Domain and email security auditing#g; s#__DD_CANONICAL_URL__#https://domaindetective.intech.cloud/tools/#g' /app/site/tools/index.html
# Hub page + hidden error banner. Upstream's site generator makes the /tools/ hub and per-tool pages; we serve only the SPA,
# so /tools/ would be blank and Blazor's error banner (hidden by upstream's own CSS) would always show. Make both.
RUN sed -i 's#</head>#<style>\#blazor-error-ui{display:none}</style></head>#' /app/site/tools/index.html \
 && { echo '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Domain Detective</title><meta name="viewport" content="width=device-width, initial-scale=1"><style>body{font:16px system-ui;max-width:760px;margin:2rem auto;padding:0 1rem}li{margin:.4rem 0}</style></head><body><h1>Domain Detective</h1><p>Domain and email security checks.</p><ul>'; \
 for s in domain-overview m365-overview message-analyzer spf dkim dmarc mx mta-sts tls-rpt bimi dns-lookup dnssec soa ns dns-propagation raw-dns-query cert-check caa dane http-headers security-txt sitemap agent-readiness rdap dnsbl dangling-cname ct-subdomains; do echo "<li><a href=\"/tools/$s/\">$s</a></li>"; done; echo '</ul></body></html>'; } > /app/site/hub.html
# Caddy static binary
RUN curl -sSL "https://github.com/caddyserver/caddy/releases/download/v2.8.4/caddy_2.8.4_linux_amd64.tar.gz" -o /tmp/caddy.tgz \
 && tar -xzf /tmp/caddy.tgz -C /usr/local/bin caddy && chmod +x /usr/local/bin/caddy && rm /tmp/caddy.tgz
# Caddyfile (each block MUST be multi-line for Caddy)
RUN printf '%s\n' \
  ':8080 {' \
  '	handle /tool-api/* {' \
  '		reverse_proxy localhost:5000' \
  '	}' \
  '	handle /tools/data/* {' \
  '		reverse_proxy localhost:5000' \
  '	}' \
  '	@hub path /tools /tools/' \
  '	handle @hub {' \
  '		root * /app/site' \
  '		rewrite * /hub.html' \
  '		file_server' \
  '	}' \
  '	handle_path /tools/* {' \
  '		root * /app/site/tools' \
  '		try_files {path} /index.html' \
  '		file_server' \
  '	}' \
  '	handle {' \
  '		redir * /tools/ 302' \
  '	}' \
  '}' > /app/Caddyfile \
 && caddy validate --config /app/Caddyfile --adapter caddyfile
# entrypoint: API on :5000 (bg) + Caddy on :8080 (fg)
RUN printf '%s\n' '#!/bin/bash' 'ASPNETCORE_URLS=http://localhost:5000 dotnet /app/host/DomainDetective.OnlineHost.dll &' 'exec caddy run --config /app/Caddyfile --adapter caddyfile' > /app/entrypoint.sh \
 && chmod +x /app/entrypoint.sh
ENV ASPNETCORE_ENVIRONMENT=Production
EXPOSE 8080
CMD ["/app/entrypoint.sh"]
