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

module Storages
  module Adapters
    module Providers
      module Sharepoint
        module Commands
          class UploadFileCommand < Base
            def call(auth_strategy:, input_data:)
              with_tagged_logger do
                split_identifier(input_data.parent_location) => { drive_id:, location: }
                info "Uploading file #{input_data.file_name} to parent location #{input_data.parent_location}"

                Authentication[auth_strategy].call(storage: @storage) do |http|
                  create_upload_session(http, drive_id, location, input_data.file_name).bind do |upload_url|
                    upload_file(http, upload_url, input_data.io).bind do |upload_response|
                      info "File successfully uploaded, fetching its file info back..."
                      fetch_file_info(http, drive_id, upload_response)
                    end
                  end
                end
              end
            end

            private

            def create_upload_session(http, drive_id, location, file_name)
              base = location.root? ? root_url(drive_id) : item_url(drive_id, location)
              request_uri = "#{base}:#{UrlBuilder.path(file_name)}:/createUploadSession"
              payload = { item: { "@microsoft.graph.conflictBehavior" => "rename", name: file_name } }

              handle_response(http.post(request_uri, json: payload)).fmap do |json|
                json[:uploadUrl]
              end
            end

            def root_url(drive_id)
              UrlBuilder.url(base_uri, "/v1.0/drives", drive_id, "/items/root")
            end

            def item_url(drive_id, location)
              UrlBuilder.url(base_uri, "/v1.0/drives", drive_id, "/items", location.path)
            end

            def upload_file(http, upload_url, io)
              file_content = io.read
              file_size = file_content.bytesize
              content_range = file_size.zero? ? "bytes 0-0/0" : "bytes 0-#{file_size - 1}/#{file_size}"

              handle_response(
                http.put(upload_url, body: file_content, headers: { "Content-Range" => content_range })
              )
            end

            def fetch_file_info(http, drive_id, upload_response)
              file_id = upload_response[:id]

              unless file_id.present?
                return Failure(Results::Error.new(payload: upload_response, source: self.class,
                                                  code: :error))
              end

              item_id = Peripherals::ParentFolder.new(file_id)
              drive_item_query.call(http:, drive_id:, item_id:, fields: Queries::FileInfoQuery::FIELDS)
                .bind { |json| storage_file_transformer.transform(json) }
            end

            def handle_response(response)
              error = Results::Error.new(payload: response, source: self.class)

              case response
              in { status: 200..299 }
                Success(response.json(symbolize_keys: true))
              in { status: 401 }
                Failure(error.with(code: :unauthorized))
              in { status: 403 }
                Failure(error.with(code: :forbidden))
              in { status: 404 }
                Failure(error.with(code: :not_found))
              in { status: 409 }
                Failure(error.with(code: :conflict))
              else
                Failure(error.with(code: :error))
              end
            end

            def drive_item_query
              @drive_item_query ||= Queries::Internal::DriveItemQuery.new(@storage)
            end

            def storage_file_transformer
              @storage_file_transformer ||= StorageFileTransformer.new(site_name)
            end
          end
        end
      end
    end
  end
end
