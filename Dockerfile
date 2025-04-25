FROM node:24-bookworm-slim AS web
WORKDIR /src/web
COPY web/package*.json ./
RUN npm ci
COPY web/ ./
RUN npm run build

FROM mcr.microsoft.com/dotnet/sdk:10.0 AS api
WORKDIR /src
COPY backend/ShelfCheck.csproj ./
RUN dotnet restore
COPY backend/ ./
COPY --from=web /src/backend/wwwroot/ wwwroot/
RUN dotnet publish --no-restore -c Release -o /publish

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=api /publish/ ./
ENV ASPNETCORE_HTTP_PORTS=8080 ASPNETCORE_ENVIRONMENT=Production Demo=true
USER $APP_UID
EXPOSE 8080
ENTRYPOINT ["dotnet","ShelfCheck.dll"]
