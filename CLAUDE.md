# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Development Commands

### Setup
```bash
./bin/setup_dev              # Initial setup: dependencies, DB, git hooks
./bin/dev                    # Start all services (Rails + Angular + Jobs)
```

### Testing
```bash
# Full suite
bundle exec rake spec

# Single test file
RAILS_ENV=test bundle exec rspec spec/models/work_package_spec.rb

# Specific test example
RAILS_ENV=test bundle exec rspec spec/features/login_spec.rb:42

# Parallel testing (uses all CPU cores)
RAILS_ENV=test ./bin/rails parallel:spec

# Frontend tests
npm test
```

### Linting
```bash
bundle exec rubocop          # Ruby linting
bundle exec dirty-rubocop    # Auto-fix Ruby issues
cd frontend && npm run lint  # TypeScript/Angular linting
bundle exec erb_lint         # ERB template linting
```

### Database
```bash
RAILS_ENV=development rails db:migrate
RAILS_ENV=test rails db:test:prepare
```

## Architecture Overview

### Hybrid Rails + Angular Application
- **Backend**: Rails 8.0.4 with Hotwire/Turbo
- **Frontend**: Angular 20 + Stimulus controllers
- **API**: REST v3 using Grape + HAL/JSON (Roar gem)
- **Background Jobs**: GoodJob (~4.12.0)
- **Database**: PostgreSQL with Active Record

### Key Directory Structure
```
app/
├── models/           # Active Record models
├── services/         # Business logic (Contract → Service → Model pattern)
├── workers/          # Background jobs
├── controllers/      # Rails controllers
└── components/       # View components (Hotwire)

modules/              # 29+ modular features (webhooks, bim, team_planner, etc.)
├── [module_name]/
│   ├── app/          # Standard Rails structure
│   └── spec/

lib/api/v3/          # API v3 infrastructure
├── decorators/       # HAL representers (Roar)
└── [endpoints]/

frontend/src/app/    # Angular application
├── features/         # Feature modules
└── core/            # Core services
```

### Module Pattern
Each module in `modules/` follows Rails structure. Loaded via `Gemfile.modules`.

### API Structure (v3)
- **Pattern**: HAL/JSON using Roar gem representers
- **Location**: `/lib/api/v3/` for endpoints, `/lib/api/decorators/` for representers
- **Contracts**: `/app/contracts/api/v3/` for input validation
- **Example**: `API::V3::WorkPackages::WorkPackageRepresenter`

### Background Jobs
- **Base Class**: `ApplicationJob` (GoodJob)
- **Location**: `/app/workers/` (core), `/modules/*/app/workers/` (modules)
- **Webhook Jobs**: Inherit from `RepresentedWebhookJob`, use API representers for payload
- **Example**: `WorkPackageWebhookJob` sends webhooks on work package changes

### Service Layer
- **Pattern**: Contracts (validation) → Services (business logic) → Models (persistence)
- **Location**: `/app/services/` organized by domain
- **Concerns**: Reusable patterns in `/app/services/concerns/`

## Git Workflow

- **Main branch**: `dev` (development)
- **Feature branches**: `feature/<description>`
- **Hotfix branches**: `hotfix/XYZ` → targets `release/*`
- **PR Requirements**: CLA signature required, clear description, auto-closed after 30 days inactivity
- **CI Skip**: Add `[ci skip]` to commit message for docs-only changes

## Testing Standards

- **Unit Tests**: Models, services (RSpec, mocked/stubbed, use FactoryBot)
- **Integration Tests**: Services with DB access
- **Feature Tests**: Full stack with Capybara + Selenium/Cuprite
- **AAA Pattern**: Arrange-Act-Assert
- **Parallel Testing**: Use `PARALLEL_TEST_PROCESSORS` env var

## Code Standards

### Ruby/Rails
- **Ruby**: 3.4.7
- **Rails**: 8.0.4
- **Linter**: RuboCop with `rubocop-openproject` plugin
- **Config**: `.rubocop.yml`

### TypeScript/Angular
- **Angular**: 20.3.12
- **TypeScript**: 5.8+
- **ESLint**: Flat config in `frontend/eslint.config.mjs`
- **Testing**: Jasmine/Karma

## Key Entry Points

- **Work Package Logic**: `/app/models/work_package.rb` + `/app/services/work_packages/`
- **API Endpoints**: Create representers in `/lib/api/decorators/` + API routes
- **Background Jobs**: Create in `/app/workers/` inheriting `ApplicationJob`
- **Frontend Features**: Angular components in `frontend/src/app/features/`
- **Webhooks**: Modify `/modules/webhooks/`
- **New Module**: Create in `/modules/[name]/` following Rails structure, load via `Gemfile.modules`
