#include "DataPool.h"

AbstractDataBlock::AbstractDataBlock(int id) : id(id) {}

ReadParseDataBlock::ReadParseDataBlock(int id) : AbstractDataBlock(id) {}

void ReadParseDataBlock::print() const {
    std::cout << "ReadParseDataBlock: id=" << this->id << "\n";
    // printf("ReadParseDataBlock: id=%d\n", this -> id);
}

ParseProcessBlock::ParseProcessBlock(int id) : AbstractDataBlock(id) {}

void ParseProcessBlock::print() const {
    std::cout << "ParseProcessBlock: id=" << this->id << "\n";
    // printf("ParseProcessBlock: id=%d\n", this -> id);
}


// ParseMTDBlock::ParseMTDBlock(int id) : AbstractDataBlock(id) {}

// void ParseMTDBlock::print() const {
//     std::cout << "ParseMTDBlock: id=" << this->id << "\n";
// }




int DoubleLinkedQueue::getCount() {
    int ret;
    pthread_mutex_lock(&queue_mutex);
    ret = count;
    pthread_mutex_unlock(&queue_mutex);
    return ret;
}

bool DoubleLinkedQueue::isEmpty() const {
    return head == nullptr && rear == nullptr;
}

// 头部增加1个块
void DoubleLinkedQueue::push(AbstractDataBlock* newBlock) {
    sem_wait(&sem_empty);
    pthread_mutex_lock(&queue_mutex);
    if(head == nullptr){
        head = newBlock;
        rear = head;
    } else {
        newBlock->next = head;
        head->prev = newBlock;
        head = newBlock;
    }
    count++;
    pthread_mutex_unlock(&queue_mutex);
    sem_post(&sem_full);
}

// 尾部取出1个块
AbstractDataBlock* DoubleLinkedQueue::pop() {
    sem_wait(&sem_full);
    pthread_mutex_lock(&queue_mutex);
    AbstractDataBlock* current = rear;
    if (rear != nullptr) {
        AbstractDataBlock* prevBlock = rear->prev;
        if (prevBlock != nullptr) {
            prevBlock->next = nullptr;
            rear->prev = nullptr;
            rear = prevBlock;
        } else {
            head = nullptr;
            rear = nullptr;
        }
        count--;
    } else {
        current = nullptr;
    }
    pthread_mutex_unlock(&queue_mutex);
    sem_post(&sem_empty);
    return current;
}

// 打印链表
void DoubleLinkedQueue::print() const {
    AbstractDataBlock* current = head;
    while (current) {
        current->print();
        current = current->next;
    }
    std::cout << "\n";
}

// 打印链表元素id
void DoubleLinkedQueue::printAll(char* pre) {
    std::string buffer;
    char temp[16];
    AbstractDataBlock* current = head;

    //        sprintf(buffer, "%s", pre);
    if (current != nullptr) {
        while (current) {
            sprintf(temp, "%d ", current->id);
            buffer.append(temp);
            current = current->next;
        }
    } else {
        buffer.append("null");
    }
    std::cout << pre << buffer << std::endl;
    // threadLogger("%s%s\n", pre, buffer.c_str());
}

DoubleLinkedQueue::DoubleLinkedQueue(int size) {

    pthread_mutex_init(&queue_mutex, NULL);
    sem_init(&sem_empty, 0, size);
    sem_init(&sem_full, 0, 0);

}

DoubleLinkedQueue::~DoubleLinkedQueue() {
    while (!isEmpty()) {
        AbstractDataBlock* current = pop();
        delete current;
    }
    pthread_mutex_destroy(&queue_mutex);
    sem_destroy(&sem_empty);
    sem_destroy(&sem_full);
}


// 20250424:
/**
 * 中安锐达项目：读取-解帧数据块
 */
RSVDReadParseBlock::RSVDReadParseBlock(int id) : AbstractDataBlock(id) {}

void RSVDReadParseBlock::print() const {
    std::cout << "RSVDReadParseBlock: id=" << this -> id << "\n";
}


/**
 * 中安锐达项目：解帧-处理数据块
 */
RSVDParseProcessBlock::RSVDParseProcessBlock(int id) : AbstractDataBlock(id) {}

void RSVDParseProcessBlock::print() const {
    std::cout << "RSVDParseProcessBlock: id=" << this -> id << "\n";
}


/**
 * 中安锐达项目：处理-回送数据块
 */
RSVDProcessPackBlock::RSVDProcessPackBlock(int id) : AbstractDataBlock(id) {}

void RSVDProcessPackBlock::print() const {
    std::cout << "RSVDProcessPackBlock: id=" << this -> id << "\n";
}