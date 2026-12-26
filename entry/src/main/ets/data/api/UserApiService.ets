import { http } from '@kit.NetworkKit';
import { ApiConfig, ApiEndpoints, ApiHeaders, HttpStatus } from './ApiConfig';
import {
  PaginatedUsersResponse,
  SingleUserResponse,
  CreateUserResponseDto,
  UpdateUserResponseDto,
  UserDtoMapper
} from './dto/UserDto';
import { User, UserImpl, CreateUserRequest, UpdateUserRequest, PaginatedUsers } from '../../domain/models/User';
import { Result, ResultFactory } from '../../domain/models/Result';
import { AppError, AppErrorFactory } from '../../domain/models/AppError';
import { parseJson } from '../../core/utils/Json';
import { InterceptedHttpClient } from '../../core/network/HttpInterceptor';


/**
 * API service for user-related network operations.
 * Handles all HTTP communication with the reqres.in API.
 */
export class UserApiService {
  private httpClient: InterceptedHttpClient;

  constructor() {
    this.httpClient = new InterceptedHttpClient();
  }

  /**
   * Fetches paginated users from the API
   */
  async getUsers(page: number = 1): Promise<Result<PaginatedUsers, AppError>> {
    const url = `${ApiConfig.BASE_URL}${ApiEndpoints.USERS}?page=${page}`;

    try {
      const response = await this.httpClient.request(url, {
        method: http.RequestMethod.GET,
        header: this.getHeaders(),
        connectTimeout: ApiConfig.TIMEOUT,
        readTimeout: ApiConfig.TIMEOUT
      });

      if (response.responseCode === HttpStatus.OK) {
        const data = parseJson<PaginatedUsersResponse>(response.result as string, 'server response');
        return ResultFactory.success(UserDtoMapper.toPaginatedDomain(data));
      } else {
        return ResultFactory.failure(AppErrorFactory.fromHttpStatus(response.responseCode));
      }
    } catch (error) {
      return ResultFactory.failure(this.handleError(error));
    }
  }

  /**
   * Fetches a single user by ID
   */
  async getUserById(userId: number): Promise<Result<User, AppError>> {
    const url = `${ApiConfig.BASE_URL}${ApiEndpoints.userById(userId)}`;

    try {
      const response = await this.httpClient.request(url, {
        method: http.RequestMethod.GET,
        header: this.getHeaders(),
        connectTimeout: ApiConfig.TIMEOUT,
        readTimeout: ApiConfig.TIMEOUT
      });

      if (response.responseCode === HttpStatus.OK) {
        const data = parseJson<SingleUserResponse>(response.result as string, 'server response');
        return ResultFactory.success(UserDtoMapper.toDomain(data.data));
      } else if (response.responseCode === HttpStatus.NOT_FOUND) {
        return ResultFactory.failure(AppErrorFactory.apiNotFound(`User ${userId}`));
      } else {
        return ResultFactory.failure(AppErrorFactory.fromHttpStatus(response.responseCode));
      }
    } catch (error) {
      return ResultFactory.failure(this.handleError(error));
    }
  }

  /**
   * Creates a new user
   */
  async createUser(request: CreateUserRequest): Promise<Result<User, AppError>> {
    const url = `${ApiConfig.BASE_URL}${ApiEndpoints.USERS}`;
    const body = UserDtoMapper.toCreateDto(request);

    try {
      const response = await this.httpClient.request(url, {
        method: http.RequestMethod.POST,
        header: this.getHeaders(),
        extraData: JSON.stringify(body),
        connectTimeout: ApiConfig.TIMEOUT,
        readTimeout: ApiConfig.TIMEOUT
      });

      if (this.isAccepted(response.responseCode)) {
        return this.readCreatedUser(response.result as string, request);
      } else {
        return ResultFactory.failure(AppErrorFactory.fromHttpStatus(response.responseCode));
      }
    } catch (error) {
      return ResultFactory.failure(this.handleError(error));
    }
  }

  /**
   * Updates an existing user
   */
  async updateUser(request: UpdateUserRequest): Promise<Result<User, AppError>> {
    const url = `${ApiConfig.BASE_URL}${ApiEndpoints.userById(request.id)}`;
    const body = UserDtoMapper.toUpdateDto(request);

    try {
      const response = await this.httpClient.request(url, {
        method: http.RequestMethod.PUT,
        header: this.getHeaders(),
        extraData: JSON.stringify(body),
        connectTimeout: ApiConfig.TIMEOUT,
        readTimeout: ApiConfig.TIMEOUT
      });

      if (this.isAccepted(response.responseCode)) {
        return ResultFactory.success(this.readUpdatedUser(response.result as string, request));
      } else if (response.responseCode === HttpStatus.NOT_FOUND) {
        return ResultFactory.failure(AppErrorFactory.fromHttpStatus(response.responseCode, `User ${request.id} not found`));
      } else {
        return ResultFactory.failure(AppErrorFactory.fromHttpStatus(response.responseCode));
      }
    } catch (error) {
      return ResultFactory.failure(this.handleError(error));
    }
  }

  /**
   * Deletes a user
   */
  async deleteUser(userId: number): Promise<Result<void, AppError>> {
    const url = `${ApiConfig.BASE_URL}${ApiEndpoints.userById(userId)}`;

    try {
      const response = await this.httpClient.request(url, {
        method: http.RequestMethod.DELETE,
        header: this.getHeaders(),
        connectTimeout: ApiConfig.TIMEOUT,
        readTimeout: ApiConfig.TIMEOUT
      });

      if (this.isAccepted(response.responseCode)) {
        return ResultFactory.success(undefined);
      } else if (response.responseCode === HttpStatus.NOT_FOUND) {
        return ResultFactory.failure(AppErrorFactory.apiNotFound(`User ${userId}`));
      } else {
        return ResultFactory.failure(AppErrorFactory.fromHttpStatus(response.responseCode));
      }
    } catch (error) {
      return ResultFactory.failure(this.handleError(error));
    }
  }

  /**
   * Cleanup resources
   */
  destroy(): void {
    this.httpClient.destroy();
  }

  private isAccepted(status: number): boolean {
    return status >= 200 && status < 300;
  }

  /**
   * The server has created the user, so an answer without a usable id must not count as a
   * connection problem: that would send the same user again and again.
   */
  private readCreatedUser(body: string, request: CreateUserRequest): Result<User, AppError> {
    try {
      const data = parseJson<CreateUserResponseDto>(body, 'server response');
      const user = UserDtoMapper.createResponseToDomain(data, request);
      if (Number.isInteger(user.id) && user.id > 0) {
        return ResultFactory.success(user);
      }
    } catch {
      // Reported below
    }
    return ResultFactory.failure(AppErrorFactory.parseError('created user without an id'));
  }

  /** The server has accepted the update; what the answer leaves out is what was sent */
  private readUpdatedUser(body: string, request: UpdateUserRequest): User {
    try {
      const data = parseJson<UpdateUserResponseDto>(body, 'server response');
      return UserDtoMapper.updateResponseToDomain(data, request);
    } catch {
      return UserImpl.create(request.id, request.email, request.firstName, request.lastName, request.avatar);
    }
  }

  /**
   * Gets standard headers for API requests
   */
  private getHeaders(): Record<string, string> {
    const headers: Record<string, string> = {};
    headers['Content-Type'] = ApiHeaders.CONTENT_TYPE;
    headers['Accept'] = ApiHeaders.ACCEPT;
    headers['x-api-key'] = ApiConfig.API_KEY;
    return headers;
  }

  /**
   * Handles network errors and converts them to AppError
   */
  private handleError(error: Error | Object): AppError {
    if (error instanceof Error) {
      const message = error.message.toLowerCase();
      if (message.includes('timeout')) {
        return AppErrorFactory.networkTimeout();
      } else if (message.includes('network') || message.includes('connection')) {
        return AppErrorFactory.noConnection();
      }
      return AppErrorFactory.networkError(error.message, error);
    }
    return AppErrorFactory.unknown();
  }
}
