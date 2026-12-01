# Builds the Sort Lab server from the REPOSITORY ROOT (used by Google Cloud Build / Cloud Run,
# which always uses the repo root as the build context).
# server/Dockerfile is the same build with server/ as the context (used by docker compose).
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY server/SortLab.Engine/SortLab.Engine.csproj SortLab.Engine/
COPY server/SortLab.Server/SortLab.Server.csproj SortLab.Server/
RUN dotnet restore SortLab.Server/SortLab.Server.csproj
COPY server/SortLab.Engine/ SortLab.Engine/
COPY server/SortLab.Server/ SortLab.Server/
RUN dotnet publish SortLab.Server/SortLab.Server.csproj -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app .
ENV ASPNETCORE_URLS=http://+:8080 \
    ASPNETCORE_ENVIRONMENT=Production \
    Database__Provider=Postgres
EXPOSE 8080
USER $APP_UID
ENTRYPOINT ["dotnet", "SortLab.Server.dll"]
