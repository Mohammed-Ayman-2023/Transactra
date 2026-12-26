# syntax=docker/dockerfile:1
# Transactra: hosted banking sandbox (ASP.NET Core 8 + MySQL 8).
FROM mcr.microsoft.com/dotnet/sdk:8.0 AS build
WORKDIR /src
COPY src/Transactra.Web/Transactra.Web.csproj src/Transactra.Web/
RUN dotnet restore src/Transactra.Web/Transactra.Web.csproj
COPY src/ src/
COPY sql/mysql/ sql/mysql/
RUN dotnet publish src/Transactra.Web/Transactra.Web.csproj -c Release -o /app --no-restore /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:11.0 AS runtime
WORKDIR /app
ENV ASPNETCORE_URLS=http://+:8080 \
    ASPNETCORE_ENVIRONMENT=Production \
    DataProtection__KeysPath=/keys \
    DOTNET_RUNNING_IN_CONTAINER=true
RUN mkdir -p /keys && chown app:app /keys
COPY --from=build --chown=app:app /app .
USER app
EXPOSE 8080
VOLUME ["/keys"]
ENTRYPOINT ["dotnet", "Transactra.Web.dll"]
