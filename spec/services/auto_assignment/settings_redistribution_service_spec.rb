require 'rails_helper'

RSpec.describe AutoAssignment::SettingsRedistributionService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: true) }
  let(:assignment_policy) { create(:assignment_policy, account: account) }

  before do
    account.enable_features!('assignment_v2')
    create(:inbox_assignment_policy, inbox: inbox, assignment_policy: assignment_policy)
  end

  describe '.enqueue_for_inbox' do
    it 'enqueues redistribution when inbox is eligible' do
      expect(AutoAssignment::AssignmentJob).to receive(:enqueue_for_inbox).with(inbox.id)

      described_class.enqueue_for_inbox(inbox)
    end

    it 'does not enqueue when assignment_v2 is disabled' do
      account.disable_features!('assignment_v2')

      expect(AutoAssignment::AssignmentJob).not_to receive(:enqueue_for_inbox)

      described_class.enqueue_for_inbox(inbox)
    end

    it 'does not enqueue when inbox auto assignment is disabled' do
      inbox.update!(enable_auto_assignment: false)

      expect(AutoAssignment::AssignmentJob).not_to receive(:enqueue_for_inbox)

      described_class.enqueue_for_inbox(inbox)
    end

    it 'does not enqueue when inbox has no assignment policy' do
      inbox.inbox_assignment_policy.destroy!

      expect(AutoAssignment::AssignmentJob).not_to receive(:enqueue_for_inbox)

      described_class.enqueue_for_inbox(inbox)
    end
  end

  describe '.enqueue_for_assignment_policy' do
    it 'enqueues each inbox attached to the policy' do
      other_inbox = create(:inbox, account: account, enable_auto_assignment: true)
      create(:inbox_assignment_policy, inbox: other_inbox, assignment_policy: assignment_policy)

      expect(AutoAssignment::AssignmentJob).to receive(:enqueue_for_inbox).with(inbox.id)
      expect(AutoAssignment::AssignmentJob).to receive(:enqueue_for_inbox).with(other_inbox.id)

      described_class.enqueue_for_assignment_policy(assignment_policy)
    end
  end

  describe '.enqueue_for_agent_capacity_policy' do
    let(:agent_capacity_policy) { create(:agent_capacity_policy, account: account) }

    before do
      create(:inbox_capacity_limit, agent_capacity_policy: agent_capacity_policy, inbox: inbox)
    end

    it 'enqueues each inbox limited by the capacity policy' do
      expect(AutoAssignment::AssignmentJob).to receive(:enqueue_for_inbox).with(inbox.id)

      described_class.enqueue_for_agent_capacity_policy(agent_capacity_policy)
    end
  end
end
