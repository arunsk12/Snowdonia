# ---------- Build stage ----------
FROM mcr.microsoft.com/dotnet/sdk:8.0 AS build
WORKDIR /src

# Copy ONLY project file first (better caching)
COPY SnowflakeDemo.csproj ./
RUN dotnet restore SnowflakeDemo.csproj

# Copy rest of the source
COPY . ./
RUN dotnet publish SnowflakeDemo.csproj -c Release -o /out

# ---------- Runtime stage ----------
FROM mcr.microsoft.com/dotnet/runtime:8.0
WORKDIR /app
COPY --from=build /out .
ENTRYPOINT ["dotnet", "SnowflakeDemo.dll"]
