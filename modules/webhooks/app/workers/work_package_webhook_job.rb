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

class WorkPackageWebhookJob < RepresentedWebhookJob
  attr_reader :journal

  def perform(webhook_id, resource, event_name)
    # Handle both Journal (new) and WorkPackage (backward compatibility)
    @journal = resource.is_a?(Journal) ? resource : nil
    @resource = @journal ? @journal.journable : resource

    super(webhook_id, @resource, event_name)
  end

  def payload_key
    :work_package
  end

  def payload_representer_class
    ::API::V3::WorkPackages::WorkPackageRepresenter
  end

  def project_id
    # If journal present, get project_id through journable
    # Otherwise resource is already the work package
    journal ? resource.project_id : super
  end

  def user_for_representation
    # Use the journal's user (the updater) if available
    # Fall back to User.system for backward compatibility or if user deleted
    if journal&.user_id
      User.find_by(id: journal.user_id) || User.system
    else
      User.system
    end
  end
end
