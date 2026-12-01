# Build:  docker build -t sortlab-server ./server
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY SortLab.Engine/SortLab.Engine.csproj SortLab.Engine/
COPY SortLab.Server/SortLab.Server.csproj SortLab.Server/
RUN dotnet restore SortLab.Server/SortLab.Server.csproj
COPY SortLab.Engine/ SortLab.Engine/
COPY SortLab.Server/ SortLab.Server/
RUN dotnet publish SortLab.Server/SortLab.Server.csproj -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app .
ENV ASPNETCORE_URLS=http://+:8080 \
    ASPNETCORE_ENVIRONMENT=Production \
    Database__Provider=Postgres
EXPOSE 8080
USER app
ENTRYPOINT ["dotnet", "SortLab.Server.dll"]
