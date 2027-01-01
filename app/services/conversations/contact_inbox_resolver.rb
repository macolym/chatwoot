class Conversations::ContactInboxResolver
  pattr_initialize [:contact_inbox!, { attributes: {} }, { lookup_scope: nil }, { before_create: nil }]

  def perform
    ContactInbox.transaction do
      locked = ContactInbox.lock.find(contact_inbox.id)
      find_existing_conversation(locked) || create_conversation(locked)
    end
  end

  private

  def find_existing_conversation(contact_inbox_record)
    scope = lookup_scope || contact_inbox_record.conversations
    if contact_inbox_record.inbox.lock_to_single_conversation?
      scope.order(created_at: :desc).first
    else
      scope.where.not(status: :resolved).order(created_at: :desc).first
    end
  end

  def create_conversation(contact_inbox_record)
    before_create&.call
    contact_inbox_record.conversations.create!(conversation_attributes)
  end

  def conversation_attributes
    {
      account_id: contact_inbox.inbox.account_id,
      inbox_id: contact_inbox.inbox_id,
      contact_id: contact_inbox.contact_id,
      contact_inbox_id: contact_inbox.id
    }.merge(attributes.symbolize_keys.except(:account_id, :inbox_id, :contact_id, :contact_inbox_id))
  end
end
