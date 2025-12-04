# frozen_string_literal: true

#-- copyright
# OpenProject is an open source project management software.
# Copyright (C) the OpenProject GmbH
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License version 3.
#
# OpenProject is a fork of ChiliProject, which is a fork of Redmine. The copyright follows:
# Copyright (C) 2006-2013 Jean-Philippe Lang
# Copyright (C) 2010-2013 the ChiliProject Team
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.
#
# See COPYRIGHT and LICENSE files for more details.
#++

require "spec_helper"

RSpec.describe WorkPackageWebhookJob, :webmock, type: :model do
  shared_let(:user) { create(:admin) }
  shared_let(:title) { "Some workpackage subject" }
  shared_let(:request_url) { "http://example.net/test/42" }
  shared_let(:work_package) { create(:work_package, subject: title) }
  shared_let(:webhook) { create(:webhook, all_projects: true, url: request_url, secret: nil) }

  shared_examples "a work package webhook call" do
    let(:event) { "work_package:created" }
    let(:job) { described_class.perform_now webhook.id, work_package, event }

    let(:stubbed_url) { request_url }

    let(:request_headers) do
      { content_type: "application/json", accept: "application/json" }
    end

    let(:response_code) { 200 }
    let(:response_body) { "hook called" }
    let(:response_headers) do
      { content_type: "text/plain", x_spec: "foobar" }
    end

    let(:stub) do
      stub_request(:post, stubbed_url.sub("http://", ""))
        .with(
          body: hash_including(
            "action" => event,
            "work_package" => hash_including(
              "_type" => "WorkPackage",
              "subject" => title
            )
          ),
          headers: request_headers
        )
        .to_return(
          status: response_code,
          body: response_body,
          headers: response_headers
        )
    end

    subject { job }

    before do
      allow(Webhooks::Webhook).to receive(:find).with(webhook.id).and_return(webhook)
      stub
    end

    it "requests with all projects" do
      expect(webhook)
        .to receive(:enabled_for_project?).with(work_package.project_id)
        .and_call_original

      subject
      expect(stub).to have_been_requested
    end

    it "does not request when project does not match" do
      expect(webhook)
        .to receive(:enabled_for_project?).with(work_package.project_id)
        .and_return(false)

      subject
      expect(stub).not_to have_been_requested
    end

    describe "successful flow" do
      before do
        subject
      end

      it "calls the webhook url" do
        expect(stub).to have_been_requested
      end

      it "creates a log for the call" do
        log = Webhooks::Log.last

        expect(log.webhook).to eq webhook
        expect(log.url).to eq webhook.url
        expect(log.event_name).to eq event
        expect(log.request_headers).to eq request_headers
        expect(log.response_code).to eq response_code
        expect(log.response_body).to eq response_body
        expect(log.response_headers).to eq response_headers
      end
    end
  end

  describe "triggering a work package update" do
    it_behaves_like "a work package webhook call" do
      let(:event) { "work_package:updated" }
    end
  end

  describe "triggering a work package creation" do
    it_behaves_like "a work package webhook call" do
      let(:event) { "work_package:created" }
    end
  end

  describe "triggering a work package update with an invalid url" do
    it_behaves_like "a work package webhook call" do
      let(:event) { "work_package:updated" }
      let(:response_code) { 404 }
      let(:response_body) { "not found" }
    end
  end

  describe "triggering a work package with an admin only custom field set on the embedded project Regression #62444" do
    shared_let(:project) { work_package.project }
    shared_let(:custom_field) do
      create(:project_custom_field, :string, admin_only: true, projects: [project])
    end
    shared_let(:custom_value) do
      create(:custom_value,
             custom_field:,
             customized: project,
             value: "wat")
    end

    it_behaves_like "a work package webhook call" do
      let(:event) { "work_package:created" }

      it "includes the custom field value" do
        subject

        expect(stub).to have_been_requested

        log = Webhooks::Log.last
        embedded_project = JSON.parse(log.request_body)["work_package"]["_embedded"]["project"]
        expect(embedded_project[custom_field.attribute_name(:camel_case)]).to eq "wat"
      end
    end
  end

  describe "webhook with updater from journal" do
    let(:author) { create(:user, firstname: "Original", lastname: "Author") }
    let(:updater) { create(:user, firstname: "Update", lastname: "User") }
    let(:work_package) { create(:work_package, author:, subject: title) }
    let(:journal) do
      work_package.add_journal(user: updater, notes: "Updated the work package")
      work_package.save!
      work_package.journals.last
    end

    it_behaves_like "a work package webhook call" do
      let(:event) { "work_package:updated" }
      let(:job) { described_class.perform_now webhook.id, journal, event }

      it "shows updater name in webhook payload, not author" do
        subject
        expect(stub).to have_been_requested

        log = Webhooks::Log.last
        payload = JSON.parse(log.request_body)

        # Verify the webhook payload structure
        work_package_data = payload["work_package"]
        links = work_package_data["_links"]

        # Check that author link still points to original author (this doesn't change)
        expect(links.dig("author", "href")).to include("/api/v3/users/#{author.id}")

        # Verify updater context is used in the payload
        payload_str = payload.to_json

        # The updater's ID should appear in permission-based action links
        expect(payload_str).to include("users/#{updater.id}")

        # The payload should reference both author (creator) and updater
        user_ids_in_payload = payload_str.scan(/\/api\/v3\/users\/(\d+)/).flatten.uniq.map(&:to_i)
        expect(user_ids_in_payload).to include(author.id) # Original creator
        expect(user_ids_in_payload).to include(updater.id) # Person who made the update

        # The updater appears in action links (like addWatcher) generated with their permissions
        # This ensures webhook consumers can identify who triggered the update
      end
    end
  end

  describe "backward compatibility with work_package parameter" do
    it_behaves_like "a work package webhook call" do
      let(:event) { "work_package:created" }
      let(:job) { described_class.perform_now webhook.id, work_package, event }

      it "still works when passing work_package directly" do
        expect { subject }.not_to raise_error
        expect(stub).to have_been_requested
      end
    end
  end

  describe "when journal user has been deleted" do
    let(:updater) { create(:user) }
    let(:journal) do
      work_package.add_journal(user: updater, notes: "Updated")
      work_package.save!
      work_package.journals.last
    end

    before { updater.destroy }

    it_behaves_like "a work package webhook call" do
      let(:event) { "work_package:updated" }
      let(:job) { described_class.perform_now webhook.id, journal, event }

      it "falls back to system user gracefully" do
        expect { subject }.not_to raise_error
        expect(stub).to have_been_requested
      end
    end
  end

  describe "triggering work package with journal and admin custom field (PR #18590 regression)" do
    shared_let(:project) { work_package.project }
    shared_let(:custom_field) do
      create(:project_custom_field, :string, admin_only: true, projects: [project])
    end
    shared_let(:custom_value) do
      create(:custom_value,
             custom_field:,
             customized: project,
             value: "wat")
    end
    let(:updater) { create(:admin) }
    let(:journal) do
      work_package.add_journal(user: updater, notes: "Updated")
      work_package.save!
      work_package.journals.last
    end

    it_behaves_like "a work package webhook call" do
      let(:event) { "work_package:updated" }
      let(:job) { described_class.perform_now webhook.id, journal, event }

      it "includes custom field value with journal parameter" do
        subject

        expect(stub).to have_been_requested

        log = Webhooks::Log.last
        embedded_project = JSON.parse(log.request_body)["work_package"]["_embedded"]["project"]
        expect(embedded_project[custom_field.attribute_name(:camel_case)]).to eq "wat"
      end
    end
  end
end
