require 'rails_helper'

RSpec.describe Conversations::ContactInboxResolver do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, lock_to_single_conversation: false) }
  let(:contact) { create(:contact, account: account) }
  let!(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: contact) }

  describe '#perform' do
    it 'reuses an existing open conversation for the same contact inbox' do
      existing = create(:conversation, inbox: inbox, contact: contact, contact_inbox: contact_inbox, status: :open)

      result = described_class.new(contact_inbox: contact_inbox).perform

      expect(result).to eq(existing)
      expect(inbox.conversations.count).to eq(1)
    end

    it 'creates a new conversation when the previous one is resolved' do
      create(:conversation, inbox: inbox, contact: contact, contact_inbox: contact_inbox, status: :resolved)

      result = described_class.new(contact_inbox: contact_inbox).perform

      expect(result).to be_persisted
      expect(inbox.conversations.count).to eq(2)
    end

    it 'creates the conversation with the contact inbox and given attributes' do
      result = described_class.new(
        contact_inbox: contact_inbox,
        attributes: { additional_attributes: { type: 'instagram_direct_message' }, status: :pending,
                      contact_inbox_id: contact_inbox.id + 99, account_id: 0 }
      ).perform

      expect(result).to have_attributes(
        account_id: account.id,
        inbox_id: inbox.id,
        contact_id: contact.id,
        contact_inbox_id: contact_inbox.id,
        status: 'pending',
        additional_attributes: { 'type' => 'instagram_direct_message' }
      )
    end

    it 'uses a custom lookup scope when provided' do
      other_contact = create(:contact, account: account)
      create(:conversation, inbox: inbox, contact: other_contact, status: :open)
      scoped = Conversation.where(id: -1)
      result = described_class.new(contact_inbox: contact_inbox, lookup_scope: scoped).perform

      expect(result).to be_persisted
      expect(inbox.conversations.count).to eq(2)
    end

    it 'runs before_create before creating a new conversation' do
      callback = instance_double(Proc)
      allow(callback).to receive(:call).and_raise(StandardError, 'needs lock')

      expect do
        described_class.new(contact_inbox: contact_inbox, before_create: callback).perform
      end.to raise_error(StandardError, 'needs lock')
      expect(inbox.conversations.count).to eq(0)
    end

    it 'creates only one conversation under concurrent incoming requests' do
      contact_inbox
      threads = Array.new(5) do
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            described_class.new(contact_inbox: contact_inbox).perform
          end
        end
      end
      conversations = threads.map(&:value)

      expect(inbox.conversations.count).to eq(1)
      expect(conversations.map(&:id).uniq).to eq([conversations.first.id])
    end

    context 'when lock_to_single_conversation is enabled' do
      before { inbox.update!(lock_to_single_conversation: true) }

      it 'reuses the latest conversation even when resolved' do
        existing = create(:conversation, inbox: inbox, contact: contact, contact_inbox: contact_inbox, status: :resolved)

        result = described_class.new(contact_inbox: contact_inbox).perform

        expect(result).to eq(existing)
        expect(inbox.conversations.count).to eq(1)
      end
    end
  end
end
