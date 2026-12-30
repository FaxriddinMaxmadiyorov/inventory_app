# Inventories

A web application for inventory management (office equipment, library books, HR documents and so on).
Users define inventories with their own ID format and custom fields; other users fill them with items.

Ruby on Rails 8, PostgreSQL, Bootstrap 5.

Live: https://www.mfakhriddin.uz


## Running locally

Requirements: Ruby 3.2+, PostgreSQL 13+.

```bash
bundle install
cp .env.example .env        # fill in OAuth / Cloudinary keys when you have them
bin/rails db:prepare        # creates the database, runs migrations and seeds
bin/rails server
```

Open http://localhost:3000. In development the seeds create an administrator:
`admin@example.com` / `password`, plus a demo inventory.

Tests: `bin/rails test`.

### Configuration (`.env`)

| Variable | Purpose |
| --- | --- |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Google sign-in. Redirect URI: `/users/auth/google_oauth2/callback` |
| `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` | GitHub sign-in. Callback URL: `/users/auth/github/callback` |
| `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_UPLOAD_PRESET` | Image upload. The preset must be *unsigned* |
| `RESEND_API_KEY`, `MAILER_FROM` | Confirmation e-mails through the Resend API. `MAILER_FROM` must be on a domain verified in Resend |
| `SMTP_ADDRESS`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD` | Alternative to Resend: plain SMTP. With neither configured the letters are only written to the log |
| `APP_HOST` | Host used in e-mail links |
| `SALESFORCE_DOMAIN`, `SALESFORCE_CLIENT_ID`, `SALESFORCE_CLIENT_SECRET` | Salesforce integration: My Domain host (`xxx.my.salesforce.com`) and the consumer key and secret of an External Client App with the client credentials flow. Without them the "Add to CRM" action is hidden |
| `DROPBOX_APP_KEY`, `DROPBOX_APP_SECRET`, `DROPBOX_REFRESH_TOKEN` | Support tickets: a Dropbox app with the "App folder" access type and the `files.content.write` permission, and a refresh token obtained once (see below). Without them the ticket links are hidden. Optional `DROPBOX_FOLDER` puts the files into a subfolder |
| `DB_HOST`, `DB_USER`, `DB_PASSWORD` | Database connection (or `DATABASE_URL`) |

In production also set `SECRET_KEY_BASE` (`bin/rails secret`), `DATABASE_URL`, `RAILS_ENV=production`,
and run `bin/rails assets:precompile db:migrate db:seed` on deploy.

Categories are added directly in the database (`categories` table); the seeds create the initial ones.

In production the seeds do not create an administrator (there must be no account with a known password).
The first one is appointed in the database, after that admins manage each other on the Users page:

```sql
UPDATE users SET admin = true WHERE email = 'you@example.com';
```

## How it is built

### Data model

* `inventories` - title, description, category, image URL, `is_public`, `lock_version`, `api_token`, and the settings
  of the custom field slots. There are three slots for each field type, stored as plain columns:
  `custom_string1_state`, `custom_string1_name`, `custom_string1_description`, `custom_string1_show`,
  `custom_string1_position`, ... The types are `string`, `text`, `number`, `link`, `bool` and `select`.
* `items` - `custom_id`, `sequence`, `lock_version` and one column per slot: `custom_string1..3`, `custom_text1..3`,
  `custom_number1..3`, `custom_link1..3`, `custom_bool1..3`, `custom_select1..3`.
  Nothing is stored as JSON and no tables are created at run time, so all items of an inventory are always compatible
  and aggregates are ordinary SQL. Removing a field only switches its slot off; item data is never rewritten.
* `id_elements` - the ordered parts of an inventory's custom ID format.
* `tags`, `inventory_tags`, `inventory_accesses`, `posts`, `likes`, `categories`, `users`
  (`users.salesforce_account_id` and `salesforce_contact_id` are filled once the user is sent to the CRM).

`CustomField` (app/models/custom_field.rb) is a small wrapper that presents a slot as an object.

### Custom IDs

`CustomId` (app/models/custom_id.rb) generates an ID from the elements and builds a regular expression to validate
IDs edited by hand. Supported elements: fixed text, 20-bit / 32-bit / 6-digit / 9-digit random numbers, GUID,
date/time and sequence. The unique index on `(inventory_id, custom_id)` guarantees uniqueness inside an inventory;
when two users collide, the database rejects the second insert and that user edits the ID manually.

### Optimistic locking

Inventories and items have a `lock_version` column (ActiveRecord optimistic locking).

* The inventory page auto-saves every 8 seconds. Each request carries the version the page has; the server answers
  with the next version or with `409 Conflict`, after which the page stops saving and offers a reload.
* The item form carries the version in a hidden field; a stale save shows a message instead of overwriting.
* Bulk deletes send `id:lock_version` pairs, so records changed by somebody else in the meantime are not deleted.

### Salesforce integration

The profile page has an "Add to CRM" action, visible to the user and to admins. It opens a form
(`SalesforceProfile`, a form object without a table) and creates an Account with a linked Contact in Salesforce.

* `Salesforce::Client` (app/services/salesforce/client.rb) uses plain `Net::HTTP`: it requests a token with the
  OAuth 2.0 client credentials flow and creates both records with one sObject Tree request, so either both appear
  or none.
* The returned IDs are stored on the user. A user is sent only once; a row lock makes a double click wait for the
  first request instead of creating a second Account.
* Tests answer Salesforce requests from a prepared list and cannot reach the real org, even with real keys in `.env`.

### API for external applications

The owner of an inventory (or an admin) generates an API token on the Settings tab. A new token replaces the
previous one. The token gives read access to the aggregated data of that inventory only:

```bash
curl -H "Authorization: Bearer <token>" https://www.mfakhriddin.uz/api/v1/inventory
```

```json
{
  "id": 7, "title": "Laptops", "description": "Office laptops", "category": "Equipment", "items_count": 3,
  "updated_at": "2026-12-04T13:50:00Z",
  "fields": [
    { "title": "Model", "type": "string", "description": null,
      "popular": [{ "value": "Thinkpad", "count": 2 }, { "value": "Latitude", "count": 1 }] },
    { "title": "Price", "type": "number", "description": null, "filled": 2, "average": 1000.25, "min": 900.0, "max": 1100.5 },
    { "title": "In use", "type": "bool", "description": null, "checked": 2 },
    { "title": "Notes", "type": "text", "description": null, "filled": 1 }
  ]
}
```

* The token selects the inventory, so the path has no id and another inventory cannot be requested.
* Items are never exposed. The numbers come from `InventoryStats`, the same class that fills the Statistics tab.
* `Api::V1::InventoriesController` inherits from `ActionController::API`: no session, cookies or CSRF check.
  A missing or wrong token gets `401`.

The Odoo module that imports this data is in a separate repository,
https://github.com/FaxriddinMaxmadiyorov/odoo-inventory-viewer, and runs at https://odoo.mfakhriddin.uz.

### Support tickets (Power Automate)

Every page of a signed-in user has a help icon in the navigation bar and a "Create support ticket" link at the
bottom. The form asks for a summary and a priority; the rest is filled in by the application. The ticket is not
stored in the database: it is uploaded to Dropbox as a JSON file.

```json
{
  "Reported by": "Jane Roe <jane@example.com>",
  "Inventory": "Laptops",
  "Link": "https://www.mfakhriddin.uz/inventories/7",
  "Priority": "High",
  "Summary": "Cannot add an item",
  "Admins": ["admin1@example.com", "admin2@example.com"],
  "Created at": "2026-12-06T17:40:00Z"
}
```

* `Inventory` is the title of the inventory the page belongs to, or `null`. `Link` is the page the ticket was
  opened from; only addresses of this site are accepted. `Admins` are the e-mails of the admins who are not blocked.
* `SupportTicket` (app/models/support_ticket.rb) is a form object without a table.
  `Dropbox::Client` (app/services/dropbox/client.rb) uses plain `Net::HTTP`. Dropbox access tokens live for a few
  hours, so the application keeps a refresh token and exchanges it for an access token before every upload.
* Tests answer Dropbox requests from a prepared list and cannot reach Dropbox.

A cloud flow in Power Automate does the rest:

1. Dropbox, "When a file is created" in the app folder.
2. Compose and Parse JSON turn the file content into fields.
3. SMTP, "Send Email (V3)" sends an HTML e-mail to the addresses from `Admins`; the subject is
   `[Priority] Support ticket: summary`. The SMTP connection uses Resend (`smtp.resend.com`), the same service
   the application sends its own e-mails with. The Gmail connector cannot be used here: with a consumer Gmail
   account it works only with a short list of services, and Dropbox is not one of them.

The mobile notification step is left out: the Power Automate mobile app is no longer available.

Getting the refresh token (once): open

    https://www.dropbox.com/oauth2/authorize?client_id=<APP KEY>&response_type=code&token_access_type=offline

in a browser, allow access, and exchange the code that is shown:

```bash
curl https://api.dropboxapi.com/oauth2/token -d code=<CODE> -d grant_type=authorization_code -u <APP KEY>:<APP SECRET>
```

The `refresh_token` from the answer goes to `DROPBOX_REFRESH_TOKEN`.

### Other notes

* Full-text search uses PostgreSQL `tsvector` with GIN indexes on `inventories.search_text` and `items.search_text`.
* Tables never have buttons in rows: rows are selected with checkboxes and the actions are in a toolbar.
* The discussion tab polls for new posts every 3 seconds.
* Images are uploaded from the browser straight to Cloudinary (upload widget); only the URL is saved.
* Authentication: Devise with e-mail confirmation, plus Google and GitHub through OmniAuth.
* Two languages (English, Uzbek) and two themes (light, dark); the choice is saved in the user profile
  (in a cookie for guests).
* Ready-made components: Bootstrap, Bootstrap Icons, SortableJS (drag and drop), Tom Select (tags and user
  autocomplete), EasyMDE (Markdown editor), Redcarpet (Markdown rendering), Kaminari (pagination),
  Ransack (sorting and filtering of tables), caxlsx (Excel export), Cloudinary upload widget.
